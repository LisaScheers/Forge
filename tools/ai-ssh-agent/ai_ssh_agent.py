"""Dedicated SSH auth agent for AI coding agents with Touch ID unlock via 1Password
and structured audit logging.

Private keys stay in 1Password and are fetched into memory once after agent startup
(or explicit lock), triggering a single Touch ID prompt. Subsequent signing operations
proceed without prompts and write structured JSONL audit records capturing the caller
process tree, AI actor, key fingerprint, SSH userauth / session-bind host key, or
Git SSHSIG commit namespace.
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import hashlib
import json
import os
import secrets
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, padding, rsa, utils

# ---------------------------------------------------------------------------
# SSH agent wire protocol constants (draft-miller-ssh-agent)
# ---------------------------------------------------------------------------

SSH_AGENT_FAILURE = 5
SSH_AGENT_SUCCESS = 6
SSH_AGENTC_REQUEST_IDENTITIES = 11
SSH_AGENT_IDENTITIES_ANSWER = 12
SSH_AGENTC_SIGN_REQUEST = 13
SSH_AGENT_SIGN_RESPONSE = 14
SSH_AGENTC_ADD_IDENTITY = 17
SSH_AGENTC_REMOVE_IDENTITY = 18
SSH_AGENTC_REMOVE_ALL_IDENTITIES = 19
SSH_AGENTC_ADD_SMARTCARD_KEY = 20
SSH_AGENTC_REMOVE_SMARTCARD_KEY = 21
SSH_AGENTC_LOCK = 22
SSH_AGENTC_UNLOCK = 23
SSH_AGENTC_ADD_ID_CONSTRAINED = 25
SSH_AGENTC_ADD_SMARTCARD_KEY_CONSTRAINED = 26
SSH_AGENTC_EXTENSION = 27
SSH_AGENT_EXTENSION_FAILURE = 28

SSH_AGENT_RSA_SHA2_256 = 0x02
SSH_AGENT_RSA_SHA2_512 = 0x04

MUTATION_TYPES = {
    SSH_AGENTC_ADD_IDENTITY: "add_identity",
    SSH_AGENTC_REMOVE_IDENTITY: "remove_identity",
    SSH_AGENTC_REMOVE_ALL_IDENTITIES: "remove_all_identities",
    SSH_AGENTC_ADD_SMARTCARD_KEY: "add_smartcard_key",
    SSH_AGENTC_REMOVE_SMARTCARD_KEY: "remove_smartcard_key",
    SSH_AGENTC_ADD_ID_CONSTRAINED: "add_id_constrained",
    SSH_AGENTC_ADD_SMARTCARD_KEY_CONSTRAINED: "add_smartcard_key_constrained",
}

EXT_SESSION_BIND = "session-bind@openssh.com"
EXT_QUERY = "query"
EXT_STATUS = "status@ai-ssh-agent.bylisa.dev"
EXT_UNLOCK = "unlock@ai-ssh-agent.bylisa.dev"
EXT_LOCK = "lock@ai-ssh-agent.bylisa.dev"

MAX_MESSAGE_BYTES = 1024 * 1024
SSH_MSG_USERAUTH_REQUEST = 50
AUDIT_ROTATE_BYTES = 10 * 1024 * 1024
AUDIT_KEEP_FILES = 5

AI_AGENT_ENV_MARKERS = (
    "FORGE_AI_SSH_AGENT",
    "ANTIGRAVITY_AGENT",
    "T3_ACP_MCP_ENDPOINT",
    "CLAUDECODE",
)

# Filled in by Nix package build; fall back to PATH lookup in development/tests.
DEFAULT_OP_BIN = "@opBin@"
DEFAULT_SSH_KEYGEN_BIN = "@sshKeygenBin@"
DEFAULT_TOUCHID_BIN = "@touchIdBin@"


def _resolve_bin(placeholder: str, fallback: str) -> str:
    if placeholder and not placeholder.startswith("@"):
        return placeholder
    return shutil.which(fallback) or fallback


def default_config_path() -> Path:
    xdg_config = os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")
    return Path(xdg_config) / "ai-ssh-agent" / "config.json"


def default_state_dir() -> Path:
    xdg_state = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local" / "state")
    return Path(xdg_state) / "ai-ssh-agent"


def default_audit_log_path() -> Path:
    if sys.platform == "darwin":
        return Path.home() / "Library" / "Logs" / "ai-ssh-agent" / "audit.jsonl"
    return default_state_dir() / "audit.jsonl"


# ---------------------------------------------------------------------------
# SSH wire encoding / decoding helpers
# ---------------------------------------------------------------------------


class WireError(ValueError):
    """Malformed SSH wire packet."""


def pack_uint32(value: int) -> bytes:
    return struct.pack(">I", value)


def pack_string(data: bytes | str) -> bytes:
    raw = data.encode("utf-8") if isinstance(data, str) else data
    return struct.pack(">I", len(raw)) + raw


def pack_mpint(value: int) -> bytes:
    if value < 0:
        raise WireError("negative mpint not supported")
    if value == 0:
        return pack_string(b"")
    raw = value.to_bytes((value.bit_length() + 7) // 8, "big")
    if raw[0] & 0x80:
        raw = b"\x00" + raw
    return pack_string(raw)


def read_uint32(buf: bytes, offset: int) -> tuple[int, int]:
    if offset + 4 > len(buf):
        raise WireError("truncated uint32")
    return struct.unpack(">I", buf[offset : offset + 4])[0], offset + 4


def read_byte(buf: bytes, offset: int) -> tuple[int, int]:
    if offset + 1 > len(buf):
        raise WireError("truncated byte")
    return buf[offset], offset + 1


def read_string(buf: bytes, offset: int) -> tuple[bytes, int]:
    length, offset = read_uint32(buf, offset)
    if offset + length > len(buf):
        raise WireError("truncated string")
    return buf[offset : offset + length], offset + length


def pack_message(msg_type: int, payload: bytes = b"") -> bytes:
    body = bytes([msg_type]) + payload
    return struct.pack(">I", len(body)) + body


def recv_exact(sock: socket.socket, count: int) -> bytes | None:
    chunks: list[bytes] = []
    remaining = count
    while remaining > 0:
        chunk = sock.recv(remaining)
        if not chunk:
            if not chunks:
                return None
            raise WireError("unexpected EOF on agent socket")
        chunks.append(chunk)
        remaining -= len(chunk)
    return b"".join(chunks)


def read_message(sock: socket.socket) -> tuple[int, bytes] | None:
    header = recv_exact(sock, 4)
    if header is None:
        return None
    (length,) = struct.unpack(">I", header)
    if length < 1 or length > MAX_MESSAGE_BYTES:
        raise WireError(f"invalid message length: {length}")
    body = recv_exact(sock, length)
    if body is None:
        raise WireError("unexpected EOF reading message body")
    return body[0], body[1:]


def key_fingerprint(key_blob: bytes) -> str:
    digest = hashlib.sha256(key_blob).digest()
    return "SHA256:" + base64.b64encode(digest).decode("ascii").rstrip("=")


def key_type_from_blob(key_blob: bytes) -> str:
    try:
        key_type, _ = read_string(key_blob, 0)
        return key_type.decode("ascii", errors="replace")
    except WireError:
        return "unknown"


def parse_openssh_pubkey(text: str) -> tuple[bytes, str]:
    line = next((ln.strip() for ln in text.splitlines() if ln.strip() and not ln.strip().startswith("#")), "")
    if not line:
        raise ValueError("empty public key")
    parts = line.split(None, 2)
    if len(parts) < 2:
        raise ValueError("invalid OpenSSH public key format")
    blob = base64.b64decode(parts[1], validate=True)
    comment = parts[2] if len(parts) > 2 else ""
    return blob, comment


def format_openssh_pubkey(key_blob: bytes, comment: str = "") -> str:
    ktype = key_type_from_blob(key_blob)
    encoded = base64.b64encode(key_blob).decode("ascii")
    return f"{ktype} {encoded} {comment}".rstrip()


def load_private_key_any(raw_text: str) -> Any:
    raw = raw_text.strip().encode("utf-8")
    if b"BEGIN OPENSSH PRIVATE KEY" in raw:
        return serialization.load_ssh_private_key(raw, password=None)
    return serialization.load_pem_private_key(raw, password=None)


def public_blob_from_private_key(private_key: Any) -> bytes:
    pub_text = (
        private_key.public_key()
        .public_bytes(
            encoding=serialization.Encoding.OpenSSH,
            format=serialization.PublicFormat.OpenSSH,
        )
        .decode("ascii")
    )
    blob, _ = parse_openssh_pubkey(pub_text)
    return blob


def sign_with_key(private_key: Any, data: bytes, flags: int) -> bytes:
    if isinstance(private_key, ed25519.Ed25519PrivateKey):
        sig = private_key.sign(data)
        return pack_string("ssh-ed25519") + pack_string(sig)

    if isinstance(private_key, ec.EllipticCurvePrivateKey):
        curve = private_key.curve
        if isinstance(curve, ec.SECP256R1):
            alg, hash_alg = "ecdsa-sha2-nistp256", hashes.SHA256()
        elif isinstance(curve, ec.SECP384R1):
            alg, hash_alg = "ecdsa-sha2-nistp384", hashes.SHA384()
        elif isinstance(curve, ec.SECP521R1):
            alg, hash_alg = "ecdsa-sha2-nistp521", hashes.SHA512()
        else:
            raise ValueError(f"unsupported EC curve: {curve.name}")
        der_sig = private_key.sign(data, ec.ECDSA(hash_alg))
        r, s = utils.decode_dss_signature(der_sig)
        inner = pack_mpint(r) + pack_mpint(s)
        return pack_string(alg) + pack_string(inner)

    if isinstance(private_key, rsa.RSAPrivateKey):
        if flags & SSH_AGENT_RSA_SHA2_512:
            alg, hash_alg = "rsa-sha2-512", hashes.SHA512()
        elif flags & SSH_AGENT_RSA_SHA2_256:
            alg, hash_alg = "rsa-sha2-256", hashes.SHA256()
        else:
            alg, hash_alg = "ssh-rsa", hashes.SHA1()
        sig = private_key.sign(data, padding.PKCS1v15(), hash_alg)
        return pack_string(alg) + pack_string(sig)

    raise ValueError(f"unsupported private key type: {type(private_key).__name__}")


# ---------------------------------------------------------------------------
# Sign payload inspection (for clear, cryptographically verified audit logs)
# ---------------------------------------------------------------------------


def inspect_sign_payload(data: bytes) -> dict[str, Any]:
    # 1. OpenSSH SSHSIG (used by Git commit/tag signing and ssh-keygen -Y sign)
    if data.startswith(b"SSHSIG"):
        try:
            offset = 6
            namespace, offset = read_string(data, offset)
            _reserved, offset = read_string(data, offset)
            hash_alg, offset = read_string(data, offset)
            msg_hash, offset = read_string(data, offset)
            if offset == len(data):
                return {
                    "kind": "sshsig",
                    "namespace": namespace.decode("utf-8", errors="replace"),
                    "hash_algorithm": hash_alg.decode("ascii", errors="replace"),
                    "message_hash": msg_hash.hex()[:24],
                }
        except WireError:
            pass

    # 2. SSH publickey userauth (RFC 4252 §7)
    try:
        offset = 0
        session_id, offset = read_string(data, offset)
        msg_type, offset = read_byte(data, offset)
        if msg_type == SSH_MSG_USERAUTH_REQUEST:
            username, offset = read_string(data, offset)
            service, offset = read_string(data, offset)
            method, offset = read_string(data, offset)
            has_sig, offset = read_byte(data, offset)
            algorithm, offset = read_string(data, offset)
            pubkey_blob, offset = read_string(data, offset)
            if method == b"publickey" and has_sig == 1 and offset == len(data):
                return {
                    "kind": "ssh_userauth",
                    "username": username.decode("utf-8", errors="replace"),
                    "service": service.decode("ascii", errors="replace"),
                    "algorithm": algorithm.decode("ascii", errors="replace"),
                    "session_id_sha256": hashlib.sha256(session_id).hexdigest()[:16],
                    "pubkey_fingerprint": key_fingerprint(pubkey_blob),
                }
    except WireError:
        pass

    return {
        "kind": "opaque",
        "data_len": len(data),
        "data_sha256": hashlib.sha256(data).hexdigest()[:16],
    }


# ---------------------------------------------------------------------------
# Peer process inspection (who connected to our Unix socket?)
# ---------------------------------------------------------------------------


def _peer_pid_uid(sock: socket.socket) -> tuple[int | None, int | None]:
    pid: int | None = None
    uid: int | None = None
    try:
        if sys.platform == "darwin":
            # SOL_LOCAL = 0, LOCAL_PEERPID = 0x002
            pid = struct.unpack("i", sock.getsockopt(0, 0x002, 4))[0]
            try:
                # LOCAL_PEERCRED = 0x001 -> struct xucred { u_int cr_version; uid_t cr_uid; ... }
                xucred = sock.getsockopt(0, 0x001, 76)
                _ver, uid = struct.unpack("II", xucred[:8])
            except OSError:
                uid = os.getuid()
        elif hasattr(socket, "SO_PEERCRED"):
            cred = sock.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12)
            pid, uid, _gid = struct.unpack("iII", cred)
    except OSError:
        pass
    return pid, uid


def _read_process_info(pid: int) -> tuple[int, str, str] | None:
    try:
        out = subprocess.check_output(
            ["ps", "-o", "ppid=,comm=,args=", "-p", str(pid)],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=1.5,
        ).strip()
    except (subprocess.SubprocessError, OSError):
        return None
    if not out:
        return None
    line = out.splitlines()[0].strip()
    parts = line.split(None, 2)
    if len(parts) < 2:
        return None
    try:
        ppid = int(parts[0])
    except ValueError:
        return None
    comm = parts[1]
    args = parts[2] if len(parts) > 2 else comm
    return ppid, comm, args[:300]


def infer_actor(ancestry: list[dict[str, Any]]) -> str:
    joined = " ".join(f"{item.get('comm', '')} {item.get('args', '')}" for item in ancestry).lower()
    patterns = (
        ("claude", ("claude", ".claude/")),
        ("codex", ("codex", ".codex/")),
        ("antigravity", ("antigravity", "/agy", " agy ")),
        ("grok", ("grok-build", "/grok", " grok ")),
        ("muse", ("muse-code", "/muse", " muse ")),
        ("t3-code", ("t3 code", "t3code", "/.t3/")),
        ("zed", ("zed-editor", "zed nightly", "/zed ")),
    )
    for actor, needles in patterns:
        if any(needle in joined for needle in needles):
            return actor
    if ancestry:
        return Path(ancestry[0].get("comm", "unknown")).name or "unknown"
    return "unknown"


def inspect_peer(sock: socket.socket) -> dict[str, Any]:
    pid, uid = _peer_pid_uid(sock)
    ancestry: list[dict[str, Any]] = []
    if pid and pid > 0:
        cur = pid
        seen: set[int] = set()
        for _ in range(12):
            if cur <= 1 or cur in seen:
                break
            seen.add(cur)
            info = _read_process_info(cur)
            if info is None:
                break
            ppid, comm, args = info
            ancestry.append({"pid": cur, "comm": comm, "args": args})
            cur = ppid
    command = ancestry[0]["args"] if ancestry else ""
    return {
        "pid": pid,
        "uid": uid,
        "actor": infer_actor(ancestry),
        "command": command,
        "ancestry": [f"{Path(a['comm']).name}({a['pid']})" for a in ancestry],
    }


# ---------------------------------------------------------------------------
# Audit logging (JSONL with rotation + human-readable formatter)
# ---------------------------------------------------------------------------


def utc_now_iso() -> str:
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


class AuditLogger:
    def __init__(self, path: Path, max_bytes: int = AUDIT_ROTATE_BYTES, keep: int = AUDIT_KEEP_FILES):
        self.path = path
        self.max_bytes = max_bytes
        self.keep = keep
        self._lock = threading.Lock()
        self.path.parent.mkdir(parents=True, exist_ok=True)
        try:
            os.chmod(self.path.parent, 0o700)
        except OSError:
            pass

    def _rotate_if_needed(self) -> None:
        if not self.path.exists():
            return
        try:
            size = self.path.stat().st_size
        except OSError:
            return
        if size < self.max_bytes:
            return
        for idx in range(self.keep - 1, 0, -1):
            src = self.path.with_name(f"{self.path.name}.{idx}")
            dst = self.path.with_name(f"{self.path.name}.{idx + 1}")
            if src.exists():
                src.replace(dst)
        self.path.replace(self.path.with_name(f"{self.path.name}.1"))

    def _ensure_parent_dir(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        try:
            os.chmod(self.path.parent, 0o700)
        except OSError:
            pass

    def record(self, event: str, **fields: Any) -> None:
        entry = {
            "ts": utc_now_iso(),
            "event": event,
            "agent_pid": os.getpid(),
            **fields,
        }
        line = json.dumps(entry, sort_keys=True, separators=(",", ":")) + "\n"
        with self._lock:
            self._ensure_parent_dir()
            self._rotate_if_needed()
            fd = os.open(self.path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600)
            try:
                os.write(fd, line.encode("utf-8"))
            finally:
                os.close(fd)


def format_audit_line(entry: dict[str, Any]) -> str:
    ts = str(entry.get("ts", ""))[:19].replace("T", " ")
    event = str(entry.get("event", "unknown")).upper()
    peer = entry.get("peer") or {}
    actor = peer.get("actor") or entry.get("trigger") or "-"
    details: list[str] = []

    if "key_name" in entry:
        details.append(f"key={entry['key_name']}")
    elif "key_fingerprint" in entry:
        details.append(f"fp={entry['key_fingerprint']}")

    payload = entry.get("payload")
    if isinstance(payload, dict):
        kind = payload.get("kind")
        if kind == "sshsig":
            details.append(f"sshsig:{payload.get('namespace', '?')}")
        elif kind == "ssh_userauth":
            details.append(f"ssh:{payload.get('username', '?')}@{payload.get('service', 'ssh')}")
        else:
            details.append(f"opaque({payload.get('data_len', 0)}B)")

    if entry.get("bound_host_key_fingerprint"):
        details.append(f"host={entry['bound_host_key_fingerprint'][:20]}")
    if entry.get("host_key_fingerprint"):
        details.append(f"host={entry['host_key_fingerprint'][:20]}")
    if entry.get("keys_loaded") is not None:
        details.append(f"keys={entry['keys_loaded']}")
    if entry.get("duration_ms") is not None:
        details.append(f"{entry['duration_ms']}ms")
    if entry.get("mutation"):
        details.append(f"op={entry['mutation']}")
    if entry.get("reason"):
        details.append(f"reason={entry['reason']}")
    if entry.get("error"):
        details.append(f"err={entry['error']}")
    cmd = peer.get("command")
    if cmd:
        short = cmd if len(cmd) <= 80 else cmd[:77] + "..."
        details.append(f"cmd={short!r}")

    return f"{ts}  {event:<18}  {actor:<12}  {' '.join(details)}".rstrip()


# ---------------------------------------------------------------------------
# Configuration & key loading (1Password CLI + optional LocalAuthentication)
# ---------------------------------------------------------------------------


@dataclass
class KeySpec:
    name: str
    op_item_id: str | None = None
    op_vault: str | None = None
    op_account: str | None = None
    op_ref: str | None = None
    public_key: str | None = None
    public_key_file: str | None = None
    git_signing: bool = False


@dataclass
class AgentConfig:
    socket_path: Path
    audit_log_path: Path
    pubkey_cache_path: Path
    keys: list[KeySpec]
    unlock_cooldown_seconds: float = 15.0
    require_local_auth: bool = False
    op_bin: str = ""
    ssh_keygen_bin: str = ""
    touchid_bin: str = ""
    fallback_git_ssh_program: str = "/Applications/1Password.app/Contents/MacOS/op-ssh-sign"

    @classmethod
    def load(cls, path: Path | None = None) -> AgentConfig:
        cfg_path = path or default_config_path()
        data: dict[str, Any] = {}
        if cfg_path.exists():
            data = json.loads(cfg_path.read_text(encoding="utf-8"))
        state_dir = default_state_dir()
        socket_path = Path(os.path.expanduser(data.get("socket_path") or str(state_dir / "agent.sock")))
        audit_log_path = Path(os.path.expanduser(data.get("audit_log_path") or str(default_audit_log_path())))
        pubkey_cache_path = Path(
            os.path.expanduser(data.get("pubkey_cache_path") or str(socket_path.parent / "public-keys.json"))
        )
        keys: list[KeySpec] = []
        for raw in data.get("keys", []):
            keys.append(
                KeySpec(
                    name=str(raw["name"]),
                    op_item_id=raw.get("op_item_id") or None,
                    op_vault=raw.get("op_vault") or None,
                    op_account=raw.get("op_account") or None,
                    op_ref=raw.get("op_ref") or None,
                    public_key=raw.get("public_key") or None,
                    public_key_file=os.path.expanduser(raw["public_key_file"]) if raw.get("public_key_file") else None,
                    git_signing=bool(raw.get("git_signing", False)),
                )
            )
        return cls(
            socket_path=socket_path,
            audit_log_path=audit_log_path,
            pubkey_cache_path=pubkey_cache_path,
            keys=keys,
            unlock_cooldown_seconds=float(data.get("unlock_cooldown_seconds", 15.0)),
            require_local_auth=bool(data.get("require_local_auth", False)),
            op_bin=data.get("op_bin") or _resolve_bin(DEFAULT_OP_BIN, "op"),
            ssh_keygen_bin=data.get("ssh_keygen_bin") or _resolve_bin(DEFAULT_SSH_KEYGEN_BIN, "ssh-keygen"),
            touchid_bin=data.get("touchid_bin") or _resolve_bin(DEFAULT_TOUCHID_BIN, "ai-ssh-agent-touchid"),
            fallback_git_ssh_program=data.get(
                "fallback_git_ssh_program", "/Applications/1Password.app/Contents/MacOS/op-ssh-sign"
            ),
        )


@dataclass
class KeyRecord:
    name: str
    comment: str
    public_blob: bytes
    fingerprint: str
    key_type: str
    git_signing: bool
    private_key: Any | None = None


def _parse_json_stream(text: str) -> list[dict[str, Any]]:
    decoder = json.JSONDecoder()
    idx = 0
    items: list[dict[str, Any]] = []
    length = len(text)
    while idx < length:
        while idx < length and text[idx].isspace():
            idx += 1
        if idx >= length:
            break
        obj, end = decoder.raw_decode(text, idx)
        if isinstance(obj, list):
            items.extend(x for x in obj if isinstance(x, dict))
        elif isinstance(obj, dict):
            items.append(obj)
        idx = end
    return items


def _extract_op_item_private_key(item: dict[str, Any]) -> str:
    fields = item.get("fields") or []
    for field in fields:
        fid = str(field.get("id", "")).lower()
        label = str(field.get("label", "")).lower()
        ftype = str(field.get("type", "")).upper()
        if fid == "private_key" or label == "private key" or ftype == "SSHKEY":
            ssh_formats = field.get("ssh_formats")
            if isinstance(ssh_formats, dict):
                openssh = ssh_formats.get("openssh")
                if isinstance(openssh, dict) and openssh.get("value"):
                    return str(openssh["value"])
            if field.get("value"):
                return str(field["value"])
    raise RuntimeError(f"1Password item {item.get('id') or item.get('title')} has no SSH private key field")


class KeyStore:
    """Holds advertised public keys (always) and unlocked private keys (RAM-only)."""

    def __init__(self, config: AgentConfig, audit: AuditLogger):
        self.config = config
        self.audit = audit
        self._state_lock = threading.RLock()
        self._unlock_lock = threading.Lock()
        self._records: dict[bytes, KeyRecord] = {}
        self._unlocked = False
        self._unlocked_at: str | None = None
        self._last_unlock_failure_monotonic: float | None = None
        self._last_unlock_error: str | None = None
        self._load_advertised_public_keys()

    def _read_pubkey_cache(self) -> dict[str, str]:
        if not self.config.pubkey_cache_path.exists():
            return {}
        try:
            raw = json.loads(self.config.pubkey_cache_path.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                return {str(k): str(v) for k, v in raw.items()}
        except (OSError, json.JSONDecodeError):
            pass
        return {}

    def _write_pubkey_cache(self, entries: dict[str, str]) -> None:
        self.config.pubkey_cache_path.parent.mkdir(parents=True, exist_ok=True)
        try:
            os.chmod(self.config.pubkey_cache_path.parent, 0o700)
        except OSError:
            pass
        tmp = self.config.pubkey_cache_path.with_suffix(".tmp")
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        try:
            os.write(fd, (json.dumps(entries, indent=2, sort_keys=True) + "\n").encode("utf-8"))
        finally:
            os.close(fd)
        tmp.replace(self.config.pubkey_cache_path)

    def _cache_key(self, spec: KeySpec) -> str:
        return f"{spec.name}:{spec.op_item_id or spec.op_ref or ''}"

    def _load_advertised_public_keys(self) -> None:
        cached = self._read_pubkey_cache()
        records: dict[bytes, KeyRecord] = {}
        for spec in self.config.keys:
            pub_text: str | None = None
            if spec.public_key:
                pub_text = spec.public_key
            elif spec.public_key_file and Path(spec.public_key_file).exists():
                pub_text = Path(spec.public_key_file).read_text(encoding="utf-8")
            elif self._cache_key(spec) in cached:
                pub_text = cached[self._cache_key(spec)]
            if not pub_text:
                continue
            blob, comment = parse_openssh_pubkey(pub_text)
            records[blob] = KeyRecord(
                name=spec.name,
                comment=comment or spec.name,
                public_blob=blob,
                fingerprint=key_fingerprint(blob),
                key_type=key_type_from_blob(blob),
                git_signing=spec.git_signing,
                private_key=None,
            )
        with self._state_lock:
            self._records = records

    def advertised_identities(self) -> list[KeyRecord]:
        with self._state_lock:
            return list(self._records.values())

    def get_record(self, blob: bytes) -> KeyRecord | None:
        with self._state_lock:
            return self._records.get(blob)

    def status_dict(self) -> dict[str, Any]:
        with self._state_lock:
            return {
                "running": True,
                "pid": os.getpid(),
                "unlocked": self._unlocked,
                "unlocked_at": self._unlocked_at,
                "socket_path": str(self.config.socket_path),
                "audit_log_path": str(self.config.audit_log_path),
                "configured_keys": len(self.config.keys),
                "last_unlock_error": self._last_unlock_error,
                "keys": [
                    {
                        "name": rec.name,
                        "comment": rec.comment,
                        "fingerprint": rec.fingerprint,
                        "key_type": rec.key_type,
                        "git_signing": rec.git_signing,
                        "loaded": rec.private_key is not None,
                        "public_key": format_openssh_pubkey(rec.public_blob, rec.comment),
                    }
                    for rec in self._records.values()
                ],
            }

    def lock(self, peer: dict[str, Any] | None = None) -> None:
        with self._state_lock:
            for rec in self._records.values():
                rec.private_key = None
            was_unlocked = self._unlocked
            self._unlocked = False
            self._unlocked_at = None
        self.audit.record("lock", peer=peer, was_unlocked=was_unlocked)

    def _run_local_auth(self) -> None:
        if not self.config.require_local_auth:
            return
        if sys.platform != "darwin":
            return
        touchid_bin = self.config.touchid_bin
        if not touchid_bin or not Path(touchid_bin).exists():
            raise RuntimeError(f"Touch ID helper not found: {touchid_bin}")
        proc = subprocess.run(
            [touchid_bin, "Unlock AI SSH agent keys"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=60,
        )
        if proc.returncode != 0:
            detail = (proc.stderr or proc.stdout).strip() or f"exit {proc.returncode}"
            raise RuntimeError(f"Touch ID failed: {detail}")

    def _fetch_from_1password(self) -> dict[str, Any]:
        if not self.config.keys:
            raise RuntimeError("no keys configured in ai-ssh-agent config")

        fetched: dict[str, Any] = {}
        op_bin = self.config.op_bin

        # Group op_item_id entries by (account, vault) so each group is fetched in ONE op call.
        item_groups: dict[tuple[str | None, str | None], list[KeySpec]] = {}
        ref_groups: dict[str | None, list[KeySpec]] = {}

        for spec in self.config.keys:
            if spec.op_item_id:
                item_groups.setdefault((spec.op_account, spec.op_vault), []).append(spec)
            elif spec.op_ref:
                ref_groups.setdefault(spec.op_account, []).append(spec)
            else:
                raise RuntimeError(f"key {spec.name!r} must configure op_item_id or op_ref")

        for (account, vault), specs in item_groups.items():
            base_cmd = [op_bin, "item", "get", "--format", "json", "--reveal"]
            if account:
                base_cmd.extend(["--account", account])
            if vault:
                base_cmd.extend(["--vault", vault])
            if len(specs) == 1 and specs[0].op_item_id:
                cmd = [*base_cmd, specs[0].op_item_id]
                proc = subprocess.run(
                    cmd,
                    stdin=subprocess.DEVNULL,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    text=True,
                    timeout=120,
                )
            else:
                cmd = [*base_cmd, "-"]
                stdin_payload = json.dumps([{"id": spec.op_item_id} for spec in specs if spec.op_item_id])
                proc = subprocess.run(
                    cmd,
                    input=stdin_payload,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    text=True,
                    timeout=120,
                )
            if proc.returncode != 0:
                err = proc.stderr.strip() or f"op item get exited {proc.returncode}"
                raise RuntimeError(err)
            items = _parse_json_stream(proc.stdout)
            by_id = {str(item.get("id", "")): item for item in items}
            for idx, spec in enumerate(specs):
                item = by_id.get(spec.op_item_id or "")
                if item is None and idx < len(items):
                    item = items[idx]
                if item is None:
                    raise RuntimeError(f"1Password item {spec.op_item_id} not returned by op")
                priv_text = _extract_op_item_private_key(item)
                fetched[spec.name] = load_private_key_any(priv_text)

        for account, specs in ref_groups.items():
            token = secrets.token_hex(12)
            lines = []
            for idx, spec in enumerate(specs):
                lines.append(f"---AI-SSH-BEGIN-{token}-{idx}---")
                lines.append(f"{{{{ {spec.op_ref} }}}}")
                lines.append(f"---AI-SSH-END-{token}-{idx}---")
            cmd = [op_bin, "inject"]
            if account:
                cmd.extend(["--account", account])
            proc = subprocess.run(
                cmd,
                input="\n".join(lines) + "\n",
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                timeout=120,
            )
            if proc.returncode != 0:
                err = proc.stderr.strip() or f"op inject exited {proc.returncode}"
                raise RuntimeError(err)
            out = proc.stdout
            for idx, spec in enumerate(specs):
                start_marker = f"---AI-SSH-BEGIN-{token}-{idx}---\n"
                end_marker = f"\n---AI-SSH-END-{token}-{idx}---"
                start = out.find(start_marker)
                end = out.find(end_marker, start + len(start_marker)) if start != -1 else -1
                if start == -1 or end == -1:
                    raise RuntimeError(f"failed to parse op inject output for {spec.name}")
                priv_text = out[start + len(start_marker) : end]
                fetched[spec.name] = load_private_key_any(priv_text)

        return fetched

    def ensure_unlocked(
        self,
        *,
        trigger: str,
        peer: dict[str, Any] | None = None,
        bypass_cooldown: bool = False,
    ) -> None:
        with self._state_lock:
            if self._unlocked:
                return

        with self._unlock_lock:
            with self._state_lock:
                if self._unlocked:
                    return
                if not bypass_cooldown and self._last_unlock_failure_monotonic is not None:
                    elapsed = time.monotonic() - self._last_unlock_failure_monotonic
                    remaining = self.config.unlock_cooldown_seconds - elapsed
                    if remaining > 0:
                        self.audit.record(
                            "unlock_cooldown",
                            trigger=trigger,
                            peer=peer,
                            retry_after_seconds=round(remaining, 1),
                            reason=self._last_unlock_error or "recent unlock failed",
                        )
                        raise RuntimeError(
                            f"unlock cooling down ({remaining:.0f}s left after failed/cancelled unlock; "
                            "run `ai-ssh-agent unlock` to retry immediately)"
                        )

            self.audit.record("unlock_started", trigger=trigger, peer=peer)
            started = time.monotonic()
            try:
                self._run_local_auth()
                fetched = self._fetch_from_1password()
                cache_entries = self._read_pubkey_cache()
                new_records: dict[bytes, KeyRecord] = {}

                for spec in self.config.keys:
                    priv = fetched[spec.name]
                    blob = public_blob_from_private_key(priv)
                    fp = key_fingerprint(blob)

                    # Verify configured public key matches fetched private key, if supplied.
                    expected_text: str | None = None
                    if spec.public_key:
                        expected_text = spec.public_key
                    elif spec.public_key_file and Path(spec.public_key_file).exists():
                        expected_text = Path(spec.public_key_file).read_text(encoding="utf-8")

                    comment = spec.name
                    if expected_text:
                        expected_blob, expected_comment = parse_openssh_pubkey(expected_text)
                        if expected_blob != blob:
                            raise RuntimeError(
                                f"public key mismatch for {spec.name!r}: expected {key_fingerprint(expected_blob)}, "
                                f"got {fp} from 1Password"
                            )
                        if expected_comment:
                            comment = expected_comment

                    cache_entries[self._cache_key(spec)] = format_openssh_pubkey(blob, comment)
                    new_records[blob] = KeyRecord(
                        name=spec.name,
                        comment=comment,
                        public_blob=blob,
                        fingerprint=fp,
                        key_type=key_type_from_blob(blob),
                        git_signing=spec.git_signing,
                        private_key=priv,
                    )

                self._write_pubkey_cache(cache_entries)
                duration_ms = int((time.monotonic() - started) * 1000)
                with self._state_lock:
                    self._records = new_records
                    self._unlocked = True
                    self._unlocked_at = utc_now_iso()
                    self._last_unlock_failure_monotonic = None
                    self._last_unlock_error = None
                self.audit.record(
                    "unlock_succeeded",
                    trigger=trigger,
                    peer=peer,
                    keys_loaded=len(new_records),
                    fingerprints=[rec.fingerprint for rec in new_records.values()],
                    duration_ms=duration_ms,
                )
            except Exception as error:
                duration_ms = int((time.monotonic() - started) * 1000)
                with self._state_lock:
                    self._last_unlock_failure_monotonic = time.monotonic()
                    self._last_unlock_error = str(error)
                self.audit.record(
                    "unlock_failed",
                    trigger=trigger,
                    peer=peer,
                    error=str(error),
                    duration_ms=duration_ms,
                )
                raise


# ---------------------------------------------------------------------------
# SSH Agent Daemon
# ---------------------------------------------------------------------------


class AgentServer:
    def __init__(self, config: AgentConfig):
        self.config = config
        self.audit = AuditLogger(config.audit_log_path)
        self.store = KeyStore(config, self.audit)
        self._stop = threading.Event()
        self._server_sock: socket.socket | None = None

    def _handle_session_bind(self, ext_data: bytes, peer: dict[str, Any], conn_state: dict[str, Any]) -> bytes:
        try:
            offset = 0
            host_key, offset = read_string(ext_data, offset)
            session_id, offset = read_string(ext_data, offset)
            _sig, offset = read_string(ext_data, offset)
            is_forwarding, offset = read_byte(ext_data, offset)
            host_fp = key_fingerprint(host_key)
            session_hash = hashlib.sha256(session_id).hexdigest()[:16]
            conn_state["bound_host_key_fingerprint"] = host_fp
            conn_state["forwarding"] = bool(is_forwarding)
            self.audit.record(
                "session_bind",
                peer=peer,
                host_key_fingerprint=host_fp,
                session_id_sha256=session_hash,
                forwarding=bool(is_forwarding),
            )
            return pack_message(SSH_AGENT_SUCCESS)
        except WireError as error:
            self.audit.record("extension_error", peer=peer, extension=EXT_SESSION_BIND, error=str(error))
            return pack_message(SSH_AGENT_EXTENSION_FAILURE)

    def _handle_extension(self, payload: bytes, peer: dict[str, Any], conn_state: dict[str, Any]) -> bytes:
        try:
            ext_name_raw, offset = read_string(payload, 0)
            ext_name = ext_name_raw.decode("utf-8", errors="replace")
            ext_data = payload[offset:]
        except WireError:
            return pack_message(SSH_AGENT_EXTENSION_FAILURE)

        if ext_name == EXT_QUERY:
            supported = [EXT_SESSION_BIND, EXT_QUERY, EXT_STATUS, EXT_UNLOCK, EXT_LOCK]
            body = pack_string(EXT_QUERY) + b"".join(pack_string(name) for name in supported)
            return pack_message(SSH_AGENT_SUCCESS, body)

        if ext_name == EXT_SESSION_BIND:
            return self._handle_session_bind(ext_data, peer, conn_state)

        if ext_name == EXT_STATUS:
            return pack_message(SSH_AGENT_SUCCESS, pack_string(json.dumps(self.store.status_dict())))

        if ext_name == EXT_UNLOCK:
            try:
                self.store.ensure_unlocked(trigger="cli", peer=peer, bypass_cooldown=True)
                return pack_message(SSH_AGENT_SUCCESS, pack_string(json.dumps(self.store.status_dict())))
            except Exception as error:
                return pack_message(SSH_AGENT_FAILURE, pack_string(json.dumps({"error": str(error)})))

        if ext_name == EXT_LOCK:
            self.store.lock(peer=peer)
            return pack_message(SSH_AGENT_SUCCESS, pack_string(json.dumps(self.store.status_dict())))

        self.audit.record("extension_unsupported", peer=peer, extension=ext_name)
        return pack_message(SSH_AGENT_EXTENSION_FAILURE)

    def _handle_sign(self, payload: bytes, peer: dict[str, Any], conn_state: dict[str, Any]) -> bytes:
        try:
            key_blob, offset = read_string(payload, 0)
            data, offset = read_string(payload, offset)
            flags, _ = read_uint32(payload, offset)
        except WireError as error:
            self.audit.record("sign_failed", peer=peer, error=f"malformed request: {error}")
            return pack_message(SSH_AGENT_FAILURE)

        fp = key_fingerprint(key_blob)
        sign_info = inspect_sign_payload(data)
        extra_conn = {}
        if conn_state.get("bound_host_key_fingerprint"):
            extra_conn["bound_host_key_fingerprint"] = conn_state["bound_host_key_fingerprint"]
        if conn_state.get("forwarding") is not None:
            extra_conn["forwarding"] = conn_state["forwarding"]

        # Ensure keys are unlocked before deciding if this key exists (covers cold start with no cache).
        try:
            self.store.ensure_unlocked(trigger="sign_request", peer=peer, bypass_cooldown=False)
        except Exception as error:
            self.audit.record(
                "sign_denied",
                peer=peer,
                key_fingerprint=fp,
                flags=flags,
                payload=sign_info,
                reason=str(error),
                **extra_conn,
            )
            return pack_message(SSH_AGENT_FAILURE)

        record = self.store.get_record(key_blob)
        if record is None or record.private_key is None:
            self.audit.record(
                "sign_denied",
                peer=peer,
                key_fingerprint=fp,
                flags=flags,
                payload=sign_info,
                reason="requested key is not managed by ai-ssh-agent",
                **extra_conn,
            )
            return pack_message(SSH_AGENT_FAILURE)

        try:
            signature = sign_with_key(record.private_key, data, flags)
        except Exception as error:
            self.audit.record(
                "sign_failed",
                peer=peer,
                key_name=record.name,
                key_fingerprint=record.fingerprint,
                key_type=record.key_type,
                flags=flags,
                payload=sign_info,
                error=str(error),
                **extra_conn,
            )
            return pack_message(SSH_AGENT_FAILURE)

        self.audit.record(
            "sign_succeeded",
            peer=peer,
            key_name=record.name,
            key_fingerprint=record.fingerprint,
            key_type=record.key_type,
            flags=flags,
            payload=sign_info,
            **extra_conn,
        )
        return pack_message(SSH_AGENT_SIGN_RESPONSE, pack_string(signature))

    def _handle_client(self, conn: socket.socket) -> None:
        peer = inspect_peer(conn)
        conn_state: dict[str, Any] = {}
        with conn:
            conn.settimeout(120.0)
            while not self._stop.is_set():
                try:
                    msg = read_message(conn)
                except (WireError, OSError):
                    break
                if msg is None:
                    break
                msg_type, payload = msg

                if msg_type == SSH_AGENTC_REQUEST_IDENTITIES:
                    records = self.store.advertised_identities()
                    body = pack_uint32(len(records)) + b"".join(
                        pack_string(rec.public_blob) + pack_string(rec.comment) for rec in records
                    )
                    self.audit.record(
                        "list_identities",
                        peer=peer,
                        count=len(records),
                        unlocked=self.store.status_dict()["unlocked"],
                    )
                    reply = pack_message(SSH_AGENT_IDENTITIES_ANSWER, body)

                elif msg_type == SSH_AGENTC_SIGN_REQUEST:
                    reply = self._handle_sign(payload, peer, conn_state)

                elif msg_type == SSH_AGENTC_EXTENSION:
                    reply = self._handle_extension(payload, peer, conn_state)

                elif msg_type == SSH_AGENTC_LOCK:
                    self.store.lock(peer=peer)
                    reply = pack_message(SSH_AGENT_SUCCESS)

                elif msg_type == SSH_AGENTC_UNLOCK:
                    try:
                        self.store.ensure_unlocked(trigger="agent_unlock", peer=peer, bypass_cooldown=True)
                        reply = pack_message(SSH_AGENT_SUCCESS)
                    except Exception:
                        reply = pack_message(SSH_AGENT_FAILURE)

                elif msg_type in MUTATION_TYPES:
                    self.audit.record("mutation_rejected", peer=peer, mutation=MUTATION_TYPES[msg_type])
                    reply = pack_message(SSH_AGENT_FAILURE)

                else:
                    self.audit.record("unknown_message", peer=peer, msg_type=msg_type)
                    reply = pack_message(SSH_AGENT_FAILURE)

                try:
                    conn.sendall(reply)
                except OSError:
                    break

    def serve(self) -> int:
        sock_path = self.config.socket_path
        sock_path.parent.mkdir(parents=True, exist_ok=True)
        try:
            os.chmod(sock_path.parent, 0o700)
        except OSError:
            pass
        if sock_path.exists() or sock_path.is_symlink():
            sock_path.unlink()

        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        old_umask = os.umask(0o177)
        try:
            srv.bind(str(sock_path))
        finally:
            os.umask(old_umask)
        os.chmod(sock_path, 0o600)
        srv.listen(32)
        srv.settimeout(0.5)
        self._server_sock = srv

        def _request_stop(_signum: int, _frame: Any) -> None:
            self._stop.set()

        if threading.current_thread() is threading.main_thread():
            signal.signal(signal.SIGTERM, _request_stop)
            signal.signal(signal.SIGINT, _request_stop)

        self.audit.record(
            "agent_start",
            socket_path=str(sock_path),
            configured_keys=[spec.name for spec in self.config.keys],
            advertised_keys=len(self.store.advertised_identities()),
        )

        try:
            while not self._stop.is_set():
                try:
                    conn, _ = srv.accept()
                except socket.timeout:
                    continue
                except OSError:
                    if self._stop.is_set():
                        break
                    raise
                thread = threading.Thread(target=self._handle_client, args=(conn,), daemon=True)
                thread.start()
        finally:
            self.store.lock()
            srv.close()
            try:
                if sock_path.exists():
                    sock_path.unlink()
            except OSError:
                pass
            self.audit.record("agent_stop", socket_path=str(sock_path))
        return 0


# ---------------------------------------------------------------------------
# Client control helpers (status / unlock / lock / pubkey / logs / git-sign)
# ---------------------------------------------------------------------------


def call_extension(socket_path: Path, ext_name: str, ext_data: bytes = b"") -> tuple[int, dict[str, Any]]:
    if not socket_path.exists():
        raise RuntimeError(f"ai-ssh-agent is not running (socket not found: {socket_path})")
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as cli:
        cli.settimeout(130.0)
        cli.connect(str(socket_path))
        cli.sendall(pack_message(SSH_AGENTC_EXTENSION, pack_string(ext_name) + ext_data))
        reply = read_message(cli)
    if reply is None:
        raise RuntimeError("ai-ssh-agent closed the connection unexpectedly")
    msg_type, payload = reply
    if payload:
        try:
            raw, _ = read_string(payload, 0)
            return msg_type, json.loads(raw.decode("utf-8"))
        except (WireError, json.JSONDecodeError, UnicodeDecodeError):
            pass
    return msg_type, {}


def cmd_status(config: AgentConfig, as_json: bool) -> int:
    try:
        msg_type, data = call_extension(config.socket_path, EXT_STATUS)
    except (RuntimeError, OSError) as error:
        if as_json:
            print(json.dumps({"running": False, "error": str(error)}, indent=2))
        else:
            print(f"ai-ssh-agent: not running ({error})", file=sys.stderr)
        return 1
    if msg_type != SSH_AGENT_SUCCESS:
        print("ai-ssh-agent: status query failed", file=sys.stderr)
        return 1
    if as_json:
        print(json.dumps(data, indent=2))
        return 0
    state = f"UNLOCKED (since {data['unlocked_at']})" if data.get("unlocked") else "LOCKED (Touch ID on next sign)"
    print(f"State:     {state}")
    print(f"PID:       {data.get('pid')}")
    print(f"Socket:    {data.get('socket_path')}")
    print(f"Audit log: {data.get('audit_log_path')}")
    if data.get("last_unlock_error"):
        print(f"Last err:  {data['last_unlock_error']}")
    keys = data.get("keys") or []
    if not keys:
        print("Keys:      (none cached yet — run `ai-ssh-agent unlock` once)")
    else:
        print("Keys:")
        for key in keys:
            loaded = "loaded" if key.get("loaded") else "locked"
            signing = " [git-signing]" if key.get("git_signing") else ""
            print(f"  - {key['name']} ({key['key_type']}, {loaded}{signing}) {key['fingerprint']}")
    return 0


def cmd_unlock(config: AgentConfig) -> int:
    msg_type, data = call_extension(config.socket_path, EXT_UNLOCK)
    if msg_type != SSH_AGENT_SUCCESS:
        err = data.get("error") or "unlock failed"
        print(f"ai-ssh-agent unlock failed: {err}", file=sys.stderr)
        return 1
    keys = data.get("keys") or []
    print(f"Unlocked {len(keys)} key(s) in ai-ssh-agent:")
    for key in keys:
        print(f"  {key['name']}: {key['fingerprint']}")
    return 0


def cmd_lock(config: AgentConfig) -> int:
    msg_type, _ = call_extension(config.socket_path, EXT_LOCK)
    if msg_type != SSH_AGENT_SUCCESS:
        print("ai-ssh-agent lock failed", file=sys.stderr)
        return 1
    print("ai-ssh-agent locked (keys cleared from memory).")
    return 0


def cmd_pubkey(config: AgentConfig) -> int:
    msg_type, data = call_extension(config.socket_path, EXT_STATUS)
    if msg_type != SSH_AGENT_SUCCESS:
        print("ai-ssh-agent: failed to query status", file=sys.stderr)
        return 1
    keys = data.get("keys") or []
    if not keys:
        print("No cached public keys yet; run `ai-ssh-agent unlock` once.", file=sys.stderr)
        return 1
    for key in keys:
        print(key["public_key"])
    return 0


def _matches_log_filter(entry: dict[str, Any], actor: str | None, event: str | None) -> bool:
    if actor:
        peer_actor = ((entry.get("peer") or {}).get("actor") or "").lower()
        if actor.lower() not in peer_actor:
            return False
    if event:
        if event.lower() not in str(entry.get("event", "")).lower():
            return False
    return True


def cmd_logs(config: AgentConfig, lines: int, follow: bool, as_json: bool, actor: str | None, event: str | None) -> int:
    path = config.audit_log_path
    if not path.exists():
        print(f"No audit log yet at {path}", file=sys.stderr)
        return 0

    def emit(raw_line: str) -> None:
        raw_line = raw_line.strip()
        if not raw_line:
            return
        try:
            entry = json.loads(raw_line)
        except json.JSONDecodeError:
            return
        if not _matches_log_filter(entry, actor, event):
            return
        print(raw_line if as_json else format_audit_line(entry), flush=True)

    with path.open("r", encoding="utf-8") as fh:
        all_lines = fh.readlines()
        for raw_line in all_lines[-lines:] if lines > 0 else all_lines:
            emit(raw_line)
        if not follow:
            return 0
        try:
            while True:
                line = fh.readline()
                if line:
                    emit(line)
                else:
                    time.sleep(0.25)
        except KeyboardInterrupt:
            return 0


def is_ai_agent_env(config: AgentConfig, env: dict[str, str] | None = None) -> bool:
    current = env if env is not None else os.environ
    sock = current.get("SSH_AUTH_SOCK", "")
    if sock and os.path.realpath(sock) == os.path.realpath(str(config.socket_path)):
        return True
    if sock and sock == str(config.socket_path):
        return True
    return any(current.get(marker) for marker in AI_AGENT_ENV_MARKERS)


def _select_ai_signing_pubkey(config: AgentConfig) -> str:
    msg_type, data = call_extension(config.socket_path, EXT_STATUS)
    if msg_type != SSH_AGENT_SUCCESS:
        raise RuntimeError("ai-ssh-agent is unavailable")
    keys = data.get("keys") or []
    if not keys:
        # First-ever run before public key cache exists: unlock once via Touch ID.
        msg_type, data = call_extension(config.socket_path, EXT_UNLOCK)
        if msg_type != SSH_AGENT_SUCCESS:
            raise RuntimeError(data.get("error") or "failed to unlock ai-ssh-agent")
        keys = data.get("keys") or []
    if not keys:
        raise RuntimeError("ai-ssh-agent has no keys configured")
    chosen = next((k for k in keys if k.get("git_signing")), keys[0])
    return str(chosen["public_key"])


def cmd_git_sign(config: AgentConfig, git_args: list[str]) -> int:
    # Outside AI agent sessions, delegate transparently to 1Password (op-ssh-sign).
    if not is_ai_agent_env(config):
        fallback = config.fallback_git_ssh_program
        os.execv(fallback, [fallback, *git_args])

    ssh_keygen = config.ssh_keygen_bin
    # Verification operations do not require an agent or signing key rewrite.
    is_sign = False
    for idx, arg in enumerate(git_args):
        if arg == "-Y" and idx + 1 < len(git_args) and git_args[idx + 1] == "sign":
            is_sign = True
            break
    if not is_sign:
        os.execv(ssh_keygen, [ssh_keygen, *git_args])

    pubkey = _select_ai_signing_pubkey(config)
    tmp_path: str | None = None
    try:
        fd, tmp_path = tempfile.mkstemp(prefix="ai-ssh-sign-", suffix=".pub")
        try:
            os.write(fd, (pubkey.strip() + "\n").encode("utf-8"))
        finally:
            os.close(fd)

        rewritten = list(git_args)
        replaced = False
        for idx, arg in enumerate(rewritten):
            if arg == "-f" and idx + 1 < len(rewritten):
                rewritten[idx + 1] = tmp_path
                replaced = True
                break
            if arg.startswith("-f") and len(arg) > 2:
                rewritten[idx] = "-f" + tmp_path
                replaced = True
                break
        if not replaced:
            rewritten.extend(["-f", tmp_path])

        env = dict(os.environ)
        env["SSH_AUTH_SOCK"] = str(config.socket_path)
        proc = subprocess.run([ssh_keygen, *rewritten], env=env)
        return proc.returncode
    finally:
        if tmp_path:
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


def build_parser() -> argparse.ArgumentParser:
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--config", type=Path, default=argparse.SUPPRESS, help="Path to config.json")

    parser = argparse.ArgumentParser(
        prog="ai-ssh-agent",
        description="Dedicated SSH auth agent for AI coding agents with Touch ID unlock and audit logs.",
    )
    parser.add_argument("--config", type=Path, default=None, help="Path to config.json")
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("serve", parents=[common], help="Run the SSH auth agent daemon")

    p_status = sub.add_parser("status", parents=[common], help="Show agent lock state and keys")
    p_status.add_argument("--json", action="store_true", help="Output JSON")

    sub.add_parser("unlock", parents=[common], help="Unlock keys from 1Password via Touch ID now")
    sub.add_parser("lock", parents=[common], help="Clear unlocked keys from memory")
    sub.add_parser("pubkey", parents=[common], help="Print cached OpenSSH public key(s)")

    p_logs = sub.add_parser("logs", parents=[common], help="Display formatted audit logs")
    p_logs.add_argument("-n", "--lines", type=int, default=40, help="Number of recent entries (0 for all)")
    p_logs.add_argument("-f", "--follow", action="store_true", help="Follow new audit log entries")
    p_logs.add_argument("--json", action="store_true", help="Print raw JSONL entries")
    p_logs.add_argument("--actor", default=None, help="Filter by AI actor name")
    p_logs.add_argument("--event", default=None, help="Filter by event type substring")

    p_git = sub.add_parser("git-sign", parents=[common], help="Git gpg.ssh.program router (AI agent vs 1Password)")
    p_git.add_argument("git_args", nargs=argparse.REMAINDER, help="Arguments passed by git")

    return parser


def main(argv: list[str] | None = None) -> int:
    raw_argv = list(sys.argv[1:] if argv is None else argv)
    # Fast-path git-sign so flags like `-Y sign -n git -f ...` are not swallowed by argparse.
    if raw_argv and raw_argv[0] == "git-sign":
        config = AgentConfig.load()
        return cmd_git_sign(config, raw_argv[1:])
    if len(raw_argv) >= 3 and raw_argv[0] == "--config" and raw_argv[2] == "git-sign":
        config = AgentConfig.load(Path(raw_argv[1]))
        return cmd_git_sign(config, raw_argv[3:])

    args = build_parser().parse_args(raw_argv)
    config = AgentConfig.load(args.config)

    if args.command == "serve":
        return AgentServer(config).serve()
    if args.command == "status":
        return cmd_status(config, as_json=args.json)
    if args.command == "unlock":
        return cmd_unlock(config)
    if args.command == "lock":
        return cmd_lock(config)
    if args.command == "pubkey":
        return cmd_pubkey(config)
    if args.command == "logs":
        return cmd_logs(config, args.lines, args.follow, args.json, args.actor, args.event)
    if args.command == "git-sign":
        return cmd_git_sign(config, args.git_args)
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (RuntimeError, OSError, ValueError) as error:
        print(f"ai-ssh-agent: {error}", file=sys.stderr)
        sys.exit(1)
