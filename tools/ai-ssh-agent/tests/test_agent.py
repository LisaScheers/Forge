"""Unit and end-to-end tests for ai-ssh-agent."""

from __future__ import annotations

import concurrent.futures
import json
import os
import shutil
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec, ed25519, rsa

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import ai_ssh_agent as agent  # noqa: E402


def _make_ed25519_keypair() -> tuple[str, str, str]:
    priv = ed25519.Ed25519PrivateKey.generate()
    pkcs8_pem = priv.private_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    ).decode("ascii")
    openssh_priv = priv.private_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PrivateFormat.OpenSSH,
        encryption_algorithm=serialization.NoEncryption(),
    ).decode("ascii")
    openssh_pub = priv.public_key().public_bytes(
        encoding=serialization.Encoding.OpenSSH,
        format=serialization.PublicFormat.OpenSSH,
    ).decode("ascii")
    return pkcs8_pem, openssh_priv, openssh_pub


def _make_fake_op(directory: Path, items: dict[str, dict], counter_file: Path, fail_flag: Path) -> Path:
    script = directory / "fake-op"
    items_file = directory / "op-items.json"
    items_file.write_text(json.dumps(items), encoding="utf-8")
    script.write_text(
        f"""#!{sys.executable}
import json, pathlib, sys
counter = pathlib.Path({str(counter_file)!r})
count = int(counter.read_text()) if counter.exists() else 0
counter.write_text(str(count + 1))
if pathlib.Path({str(fail_flag)!r}).exists():
    print("Touch ID cancelled by user", file=sys.stderr)
    sys.exit(1)
items = json.loads(pathlib.Path({str(items_file)!r}).read_text())
args = sys.argv[1:]
if args[:2] == ["item", "get"]:
    target = args[-1]
    if target == "-":
        raw = json.loads(sys.stdin.read())
        ids = [entry["id"] for entry in raw]
    else:
        ids = [target]
    for item_id in ids:
        if item_id not in items:
            print(f"item {{item_id}} not found", file=sys.stderr)
            sys.exit(1)
        print(json.dumps(items[item_id]))
    sys.exit(0)
if args[:1] == ["inject"]:
    tpl = sys.stdin.read()
    for key, val in items.items():
        if isinstance(val, str):
            tpl = tpl.replace("{{{{ " + key + " }}}}", val)
    sys.stdout.write(tpl)
    sys.exit(0)
print(f"unexpected args: {{args}}", file=sys.stderr)
sys.exit(2)
""",
        encoding="utf-8",
    )
    script.chmod(0o755)
    return script


class WireAndCryptoTests(unittest.TestCase):
    def test_inspect_sshsig_and_userauth_payloads(self) -> None:
        sshsig = (
            b"SSHSIG"
            + agent.pack_string("git")
            + agent.pack_string(b"")
            + agent.pack_string("sha512")
            + agent.pack_string(b"\xab" * 64)
        )
        parsed = agent.inspect_sign_payload(sshsig)
        self.assertEqual(parsed["kind"], "sshsig")
        self.assertEqual(parsed["namespace"], "git")
        self.assertEqual(parsed["hash_algorithm"], "sha512")

        _, _, pub_text = _make_ed25519_keypair()
        pub_blob, _ = agent.parse_openssh_pubkey(pub_text)
        userauth = (
            agent.pack_string(b"session-id-bytes")
            + bytes([agent.SSH_MSG_USERAUTH_REQUEST])
            + agent.pack_string("git")
            + agent.pack_string("ssh-connection")
            + agent.pack_string("publickey")
            + b"\x01"
            + agent.pack_string("ssh-ed25519")
            + agent.pack_string(pub_blob)
        )
        parsed_ua = agent.inspect_sign_payload(userauth)
        self.assertEqual(parsed_ua["kind"], "ssh_userauth")
        self.assertEqual(parsed_ua["username"], "git")
        self.assertEqual(parsed_ua["service"], "ssh-connection")
        self.assertEqual(parsed_ua["pubkey_fingerprint"], agent.key_fingerprint(pub_blob))

    def test_sign_all_supported_key_types(self) -> None:
        data = b"hello world"
        # Ed25519
        ed_key = ed25519.Ed25519PrivateKey.generate()
        sig_blob = agent.sign_with_key(ed_key, data, 0)
        alg, off = agent.read_string(sig_blob, 0)
        raw_sig, _ = agent.read_string(sig_blob, off)
        self.assertEqual(alg, b"ssh-ed25519")
        ed_key.public_key().verify(raw_sig, data)

        # ECDSA P-256
        ec_key = ec.generate_private_key(ec.SECP256R1())
        ec_sig = agent.sign_with_key(ec_key, data, 0)
        alg, _ = agent.read_string(ec_sig, 0)
        self.assertEqual(alg, b"ecdsa-sha2-nistp256")

        # PKCS#8 PEM private key without ssh_formats wrapper
        pkcs8_pem, _, openssh_pub = _make_ed25519_keypair()
        loaded = agent.load_private_key_any(pkcs8_pem)
        derived_blob = agent.public_blob_from_private_key(loaded)
        expected_blob, _ = agent.parse_openssh_pubkey(openssh_pub)
        self.assertEqual(derived_blob, expected_blob)

        # RSA SHA2-512
        rsa_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        rsa_sig = agent.sign_with_key(rsa_key, data, agent.SSH_AGENT_RSA_SHA2_512)
        alg, _ = agent.read_string(rsa_sig, 0)
        self.assertEqual(alg, b"rsa-sha2-512")

    def test_cli_accepts_config_before_or_after_subcommand(self) -> None:
        parser = agent.build_parser()
        a = parser.parse_args(["--config", "/tmp/c.json", "serve"])
        b = parser.parse_args(["serve", "--config", "/tmp/c.json"])
        self.assertEqual(a.config, Path("/tmp/c.json"))
        self.assertEqual(b.config, Path("/tmp/c.json"))
        self.assertEqual(a.command, "serve")
        self.assertEqual(b.command, "serve")


class EndToEndAgentTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmpdir = Path(tempfile.mkdtemp(prefix="ai-ssh-agent-test-"))
        self.pkcs8_pem, self.openssh_priv, self.openssh_pub = _make_ed25519_keypair()
        self.pub_blob, _ = agent.parse_openssh_pubkey(self.openssh_pub)
        self.pub_fp = agent.key_fingerprint(self.pub_blob)

        self.pub_file = self.tmpdir / "ai-agent.pub"
        self.pub_file.write_text(self.openssh_pub + " ai-agent\n", encoding="utf-8")

        self.counter_file = self.tmpdir / "op-count"
        self.fail_flag = self.tmpdir / "op-fail"
        self.fake_op = _make_fake_op(
            self.tmpdir,
            {
                "vbx45j7yaxfrios7szhe4otqdq": {
                    "id": "vbx45j7yaxfrios7szhe4otqdq",
                    "title": "AI Agent SSH Key",
                    "fields": [
                        {"id": "public_key", "label": "public key", "value": self.openssh_pub},
                        {
                            "id": "private_key",
                            "label": "private key",
                            "type": "SSHKEY",
                            "value": self.pkcs8_pem,
                            "ssh_formats": {"openssh": {"value": self.openssh_priv}},
                        },
                    ],
                }
            },
            self.counter_file,
            self.fail_flag,
        )

        self.fallback_log = self.tmpdir / "fallback-called"
        self.fake_fallback = self.tmpdir / "fake-op-ssh-sign"
        self.fake_fallback.write_text(
            f"#!/bin/sh\necho \"$*\" > {str(self.fallback_log)!r}\nexit 0\n",
            encoding="utf-8",
        )
        self.fake_fallback.chmod(0o755)

        self.sock_path = self.tmpdir / "agent.sock"
        self.audit_path = self.tmpdir / "audit.jsonl"
        self.cache_path = self.tmpdir / "public-keys.json"
        self.config_path = self.tmpdir / "config.json"
        self.config_path.write_text(
            json.dumps(
                {
                    "socket_path": str(self.sock_path),
                    "audit_log_path": str(self.audit_path),
                    "pubkey_cache_path": str(self.cache_path),
                    "unlock_cooldown_seconds": 30.0,
                    "require_local_auth": False,
                    "op_bin": str(self.fake_op),
                    "ssh_keygen_bin": shutil.which("ssh-keygen") or "ssh-keygen",
                    "fallback_git_ssh_program": str(self.fake_fallback),
                    "keys": [
                        {
                            "name": "ai-agent",
                            "op_item_id": "vbx45j7yaxfrios7szhe4otqdq",
                            "public_key_file": str(self.pub_file),
                            "git_signing": True,
                        }
                    ],
                }
            ),
            encoding="utf-8",
        )
        self.config = agent.AgentConfig.load(self.config_path)
        self.server = agent.AgentServer(self.config)
        self.thread = threading.Thread(target=self.server.serve, daemon=True)
        self.thread.start()
        deadline = time.monotonic() + 5.0
        while self.server._server_sock is None and self.thread.is_alive() and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertTrue(self.thread.is_alive(), "agent server thread exited unexpectedly")
        self.assertIsNotNone(self.server._server_sock, "agent socket did not start")

    def tearDown(self) -> None:
        self.server._stop.set()
        self.thread.join(timeout=5.0)
        shutil.rmtree(self.tmpdir, ignore_errors=True)

    def _op_calls(self) -> int:
        return int(self.counter_file.read_text()) if self.counter_file.exists() else 0

    def _audit_events(self) -> list[dict]:
        return [
            json.loads(line)
            for line in self.audit_path.read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]

    def test_socket_permissions_and_locked_list_without_unlock(self) -> None:
        mode = stat.S_IMODE(self.sock_path.stat().st_mode)
        self.assertEqual(mode, 0o600)

        env = dict(os.environ, SSH_AUTH_SOCK=str(self.sock_path))
        listed = subprocess.check_output(["ssh-add", "-L"], env=env, text=True)
        self.assertIn(self.openssh_pub.split()[1], listed)
        self.assertEqual(self._op_calls(), 0, "ssh-add -L must not trigger Touch ID / op")

        msg_type, status = agent.call_extension(self.sock_path, agent.EXT_STATUS)
        self.assertEqual(msg_type, agent.SSH_AGENT_SUCCESS)
        self.assertFalse(status["unlocked"])

    def test_unlock_once_concurrent_signs_lock_and_cooldown(self) -> None:
        # Run 4 concurrent sign requests while locked -> op must be called EXACTLY ONCE.
        payload = (
            agent.pack_string(b"sess")
            + bytes([agent.SSH_MSG_USERAUTH_REQUEST])
            + agent.pack_string("lisa")
            + agent.pack_string("ssh-connection")
            + agent.pack_string("publickey")
            + b"\x01"
            + agent.pack_string("ssh-ed25519")
            + agent.pack_string(self.pub_blob)
        )

        def do_sign() -> int:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as cli:
                cli.connect(str(self.sock_path))
                # Send session-bind first, just like OpenSSH 8.9+
                host_key = self.pub_blob
                bind_payload = (
                    agent.pack_string(agent.EXT_SESSION_BIND)
                    + agent.pack_string(host_key)
                    + agent.pack_string(b"sess")
                    + agent.pack_string(b"sig")
                    + b"\x00"
                )
                cli.sendall(agent.pack_message(agent.SSH_AGENTC_EXTENSION, bind_payload))
                reply = agent.read_message(cli)
                assert reply is not None and reply[0] == agent.SSH_AGENT_SUCCESS

                req = agent.pack_string(self.pub_blob) + agent.pack_string(payload) + agent.pack_uint32(0)
                cli.sendall(agent.pack_message(agent.SSH_AGENTC_SIGN_REQUEST, req))
                reply = agent.read_message(cli)
                assert reply is not None
                return reply[0]

        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            results = list(pool.map(lambda _: do_sign(), range(4)))
        self.assertEqual(results, [agent.SSH_AGENT_SIGN_RESPONSE] * 4)
        self.assertEqual(self._op_calls(), 1, "concurrent signs after restart must invoke op only once")

        # Subsequent sign also does not re-call op.
        self.assertEqual(do_sign(), agent.SSH_AGENT_SIGN_RESPONSE)
        self.assertEqual(self._op_calls(), 1)

        # Verify audit records contain userauth + bound host key.
        events = self._audit_events()
        sign_events = [e for e in events if e["event"] == "sign_succeeded"]
        self.assertEqual(len(sign_events), 5)
        self.assertEqual(sign_events[0]["payload"]["kind"], "ssh_userauth")
        self.assertEqual(sign_events[0]["payload"]["username"], "lisa")
        self.assertEqual(sign_events[0]["bound_host_key_fingerprint"], self.pub_fp)

        # Mutations must be rejected and audited.
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as cli:
            cli.connect(str(self.sock_path))
            cli.sendall(agent.pack_message(agent.SSH_AGENTC_REMOVE_ALL_IDENTITIES))
            reply = agent.read_message(cli)
            self.assertIsNotNone(reply)
            assert reply is not None
            self.assertEqual(reply[0], agent.SSH_AGENT_FAILURE)
        self.assertTrue(any(e["event"] == "mutation_rejected" for e in self._audit_events()))

        # Lock -> simulate Touch ID cancel -> verify cooldown prevents repeated op calls.
        self.assertEqual(agent.cmd_lock(self.config), 0)
        self.fail_flag.write_text("1", encoding="utf-8")
        self.assertEqual(do_sign(), agent.SSH_AGENT_FAILURE)
        self.assertEqual(self._op_calls(), 2)
        self.assertEqual(do_sign(), agent.SSH_AGENT_FAILURE)
        self.assertEqual(self._op_calls(), 2, "cooldown must prevent spamming op after cancel")
        self.assertTrue(any(e["event"] == "unlock_cooldown" for e in self._audit_events()))

        # Clear fail flag and explicitly unlock (bypasses cooldown).
        self.fail_flag.unlink()
        self.assertEqual(agent.cmd_unlock(self.config), 0)
        self.assertEqual(self._op_calls(), 3)

    def test_git_commit_signing_router(self) -> None:
        # 1. Outside AI env: delegates to fallback op-ssh-sign.
        non_ai_env = {k: v for k, v in os.environ.items() if k not in agent.AI_AGENT_ENV_MARKERS}
        non_ai_env["SSH_AUTH_SOCK"] = "/tmp/other-agent.sock"
        proc = subprocess.run(
            [sys.executable, str(Path(agent.__file__)), "--config", str(self.config_path), "git-sign", "-Y", "sign"],
            env=non_ai_env,
            check=True,
        )
        self.assertEqual(proc.returncode, 0)
        self.assertEqual(self.fallback_log.read_text(encoding="utf-8").strip(), "-Y sign")

        # 2. Inside AI env: real `git commit -S` signs via ai-ssh-agent even when user.signingkey is Lisa's personal key.
        repo = self.tmpdir / "repo"
        repo.mkdir()
        allowed = self.tmpdir / "allowed_signers"
        allowed.write_text(f"lisa@scheers.tech {self.openssh_pub}\n", encoding="utf-8")

        wrapper = self.tmpdir / "git-sign-wrapper"
        wrapper.write_text(
            f"#!/bin/sh\nexec {sys.executable} {agent.__file__} --config {self.config_path} git-sign \"$@\"\n",
            encoding="utf-8",
        )
        wrapper.chmod(0o755)

        _, _, personal_pub = _make_ed25519_keypair()
        git_env = dict(os.environ, SSH_AUTH_SOCK=str(self.sock_path), FORGE_AI_SSH_AGENT="1")
        subprocess.run(["git", "init", "-q", str(repo)], env=git_env, check=True)
        for key, val in [
            ("user.name", "Lisa Scheers"),
            ("user.email", "lisa@scheers.tech"),
            ("user.signingkey", personal_pub),
            ("gpg.format", "ssh"),
            ("gpg.ssh.program", str(wrapper)),
            ("gpg.ssh.allowedSignersFile", str(allowed)),
            ("commit.gpgsign", "true"),
        ]:
            subprocess.run(["git", "-C", str(repo), "config", key, val], env=git_env, check=True)

        (repo / "hello.txt").write_text("hi\n", encoding="utf-8")
        subprocess.run(["git", "-C", str(repo), "add", "hello.txt"], env=git_env, check=True)
        subprocess.run(["git", "-C", str(repo), "commit", "-q", "-m", "test: signed via ai-ssh-agent"], env=git_env, check=True)
        subprocess.run(["git", "-C", str(repo), "verify-commit", "HEAD"], env=git_env, check=True)

        events = self._audit_events()
        git_signs = [
            e for e in events if e["event"] == "sign_succeeded" and (e.get("payload") or {}).get("kind") == "sshsig"
        ]
        self.assertEqual(len(git_signs), 1)
        self.assertEqual(git_signs[0]["payload"]["namespace"], "git")
        self.assertEqual(self._op_calls(), 1)

        # Verify human-readable audit log formatting works on all recorded events.
        formatted = [agent.format_audit_line(e) for e in events]
        self.assertTrue(any("SIGN_SUCCEEDED" in line and "sshsig:git" in line for line in formatted))

    def test_cold_start_without_public_key_file_caches_pubkey_on_unlock(self) -> None:
        cold_dir = self.tmpdir / "cold"
        cold_dir.mkdir()
        sock = cold_dir / "agent.sock"
        audit = cold_dir / "audit.jsonl"
        cache = cold_dir / "public-keys.json"
        cfg_path = cold_dir / "config.json"
        cfg_path.write_text(
            json.dumps(
                {
                    "socket_path": str(sock),
                    "audit_log_path": str(audit),
                    "pubkey_cache_path": str(cache),
                    "op_bin": str(self.fake_op),
                    "ssh_keygen_bin": shutil.which("ssh-keygen") or "ssh-keygen",
                    "keys": [
                        {
                            "name": "ai-agent",
                            "op_item_id": "vbx45j7yaxfrios7szhe4otqdq",
                            "git_signing": True,
                        }
                    ],
                }
            ),
            encoding="utf-8",
        )
        cfg = agent.AgentConfig.load(cfg_path)
        srv = agent.AgentServer(cfg)
        th = threading.Thread(target=srv.serve, daemon=True)
        th.start()
        try:
            deadline = time.monotonic() + 5.0
            while srv._server_sock is None and th.is_alive() and time.monotonic() < deadline:
                time.sleep(0.02)
            self.assertIsNotNone(srv._server_sock)
            # Before first unlock: no cached public keys yet.
            _, status = agent.call_extension(sock, agent.EXT_STATUS)
            self.assertEqual(status["keys"], [])
            # Unlock populates cache and derives exact public key from 1Password item.
            self.assertEqual(agent.cmd_unlock(cfg), 0)
            self.assertTrue(cache.exists())
            _, status2 = agent.call_extension(sock, agent.EXT_STATUS)
            self.assertEqual(len(status2["keys"]), 1)
            self.assertEqual(status2["keys"][0]["fingerprint"], self.pub_fp)
        finally:
            srv._stop.set()
            th.join(timeout=5.0)

    def test_audit_logger_recreates_removed_parent_directory(self) -> None:
        audit_dir = self.tmpdir / "removed-logs"
        audit_path = audit_dir / "audit.jsonl"
        logger = agent.AuditLogger(audit_path)
        shutil.rmtree(audit_dir)
        self.assertFalse(audit_dir.exists())

        logger.record("list_identities", count=1)
        self.assertTrue(audit_path.exists())
        self.assertEqual(stat.S_IMODE(audit_dir.stat().st_mode), 0o700)
        entry = json.loads(audit_path.read_text(encoding="utf-8").strip())
        self.assertEqual(entry["event"], "list_identities")
        self.assertEqual(entry["count"], 1)


if __name__ == "__main__":
    unittest.main()
