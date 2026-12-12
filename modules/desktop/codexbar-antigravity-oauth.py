"""Export Antigravity.app's consumer Google OAuth client to macOS launchd.

CodexBar <= 0.86.0 fails to discover the OAuth client pair from Antigravity
2.38+ ARM64 language_server binaries due to Go register-allocation changes
(fixed upstream in steipete/CodexBar@e6a9d802). This helper decodes the same
ARM64 Mach-O struct initializations and populates ANTIGRAVITY_OAUTH_CLIENT_ID
and ANTIGRAVITY_OAUTH_CLIENT_SECRET via launchctl setenv.
"""

from __future__ import annotations

import argparse
import mmap
import re
import struct
import subprocess
import sys
from pathlib import Path

CONSUMER_CLIENT_ID = (
    "1071006060591-tmhssin2h21lcre235vtolojh4g403ep.apps.googleusercontent.com"
)
CLIENT_ID_RE = re.compile(rb"^[0-9]+-[A-Za-z0-9_-]+\.apps\.googleusercontent\.com$")
CLIENT_SECRET_RE = re.compile(rb"^GOCSPX-[A-Za-z0-9_-]{28}$")

MH_MAGIC_64 = 0xFEEDFACF
CPU_TYPE_ARM64 = 0x0100000C
LC_SEGMENT_64 = 0x19

DEFAULT_CANDIDATES = (
    Path("/Applications/Antigravity.app/Contents/Resources/bin/language_server"),
    Path.home()
    / "Applications/Antigravity.app/Contents/Resources/bin/language_server",
)


def _decode_arm64_string_ref(
    data: bytes | mmap.mmap, offset: int
) -> tuple[int, int] | None:
    if offset % 4 != 0 or offset + 16 > len(data):
        return None
    page, add, count, store = struct.unpack_from("<4I", data, offset)
    pointer = store & 31
    count_reg = (store >> 10) & 31
    base = (store >> 5) & 31
    if not (
        pointer < 31
        and count_reg < 31
        and pointer != count_reg
        and base != pointer
        and base != count_reg
        and (page & 0x9F000000) == 0x90000000
        and (page & 31) < 31
        and (page & 31) != base
        and (add & 0xFF800000) == 0x91000000
        and ((add >> 5) & 31) == (page & 31)
        and (add & 31) == pointer
        and (count & 0xFFE0001F) == (0xD2800000 | count_reg)
    ):
        return None
    imm = (((page >> 5) & 0x7FFFF) << 2) | ((page >> 29) & 3)
    if imm & (1 << 20):
        imm -= 1 << 21
    add_imm = ((add >> 10) & 4095) << (12 if (add & (1 << 22)) else 0)
    target = (offset & ~4095) + imm * 4096 + add_imm
    length = (count >> 5) & 0xFFFF
    return (target, length)


def extract_arm64_oauth_client(
    data: bytes | mmap.mmap,
) -> tuple[str, str] | None:
    """Return (client_id, client_secret) from an ARM64 Mach-O Go binary."""
    size = len(data)
    if size < 32:
        return None
    magic, cputype, _, _, ncmds, sizeofcmds = struct.unpack_from("<6I", data, 0)
    if magic != MH_MAGIC_64 or cputype != CPU_TYPE_ARM64:
        return None
    commands_end = 32 + sizeofcmds
    if commands_end > size:
        return None

    text_end: int | None = None
    text_sections: list[tuple[int, int]] = []
    offset = 32
    for _ in range(ncmds):
        if offset + 8 > commands_end:
            return None
        cmd, cmdsize = struct.unpack_from("<2I", data, offset)
        if cmdsize < 8 or offset + cmdsize > commands_end:
            return None
        if cmd == LC_SEGMENT_64 and cmdsize >= 72:
            segname = bytes(data[offset + 8 : offset + 24]).split(b"\x00", 1)[0]
            if segname == b"__TEXT":
                fileoff, filesize = struct.unpack_from("<2Q", data, offset + 40)
                nsects = struct.unpack_from("<I", data, offset + 64)[0]
                text_end = min(size, fileoff + filesize)
                sec = offset + 72
                for _ in range(nsects):
                    if sec + 80 > offset + cmdsize:
                        return None
                    sectname = bytes(data[sec : sec + 16]).split(b"\x00", 1)[0]
                    if sectname == b"__text":
                        sec_size = struct.unpack_from("<Q", data, sec + 40)[0]
                        sec_off = struct.unpack_from("<I", data, sec + 48)[0]
                        if sec_off >= commands_end and sec_off + sec_size <= text_end:
                            text_sections.append((sec_off, sec_size))
                    sec += 80
        offset += cmdsize

    if text_end is None:
        return None

    first_client: tuple[str, str] | None = None
    for start, length in text_sections:
        pos = start
        end = start + length
        while True:
            idx = data.find(b"\xa9", pos, end)
            if idx == -1:
                break
            pos = idx + 1
            record = idx - 15
            if record < start or record > end - 32 or record % 4 != 0:
                continue
            id_store = struct.unpack_from("<I", data, record + 12)[0]
            sec_store = struct.unpack_from("<I", data, record + 28)[0]
            if (id_store & 0xFFFF8000) != 0xA9000000 or (
                sec_store & 0xFFFF8000
            ) != 0xA9010000:
                continue
            if ((id_store >> 5) & 31) != ((sec_store >> 5) & 31):
                continue
            id_ref = _decode_arm64_string_ref(data, record)
            sec_ref = _decode_arm64_string_ref(data, record + 16)
            if id_ref is None or sec_ref is None:
                continue
            id_off, id_len = id_ref
            sec_off, sec_len = sec_ref
            if not (30 <= id_len <= 256 and sec_len == 35):
                continue
            if not (
                commands_end <= id_off <= text_end - id_len
                and commands_end <= sec_off <= text_end - sec_len
            ):
                continue
            raw_id = bytes(data[id_off : id_off + id_len])
            raw_sec = bytes(data[sec_off : sec_off + sec_len])
            if not (CLIENT_ID_RE.match(raw_id) and CLIENT_SECRET_RE.match(raw_sec)):
                continue
            client = (raw_id.decode("ascii"), raw_sec.decode("ascii"))
            if client[0] == CONSUMER_CLIENT_ID:
                return client
            if first_client is None:
                first_client = client
    return first_client


def extract_from_path(path: Path) -> tuple[str, str] | None:
    with path.open("rb") as handle:
        with mmap.mmap(handle.fileno(), 0, access=mmap.ACCESS_READ) as mapped:
            return extract_arm64_oauth_client(mapped)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Export Antigravity.app's OAuth client to macOS launchd."
    )
    parser.add_argument(
        "binary",
        nargs="?",
        type=Path,
        help="Optional path to Antigravity's language_server binary.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print the discovered client ID without calling launchctl.",
    )
    args = parser.parse_args(argv)

    candidates = (args.binary,) if args.binary is not None else DEFAULT_CANDIDATES
    binary = next((candidate for candidate in candidates if candidate.is_file()), None)
    if binary is None:
        return 0

    client = extract_from_path(binary)
    if client is None:
        print(
            f"No Antigravity OAuth client found in {binary}",
            file=sys.stderr,
        )
        return 1

    client_id, client_secret = client
    if args.dry_run:
        print(client_id)
        return 0

    subprocess.run(
        ["/bin/launchctl", "setenv", "ANTIGRAVITY_OAUTH_CLIENT_ID", client_id],
        check=True,
    )
    subprocess.run(
        [
            "/bin/launchctl",
            "setenv",
            "ANTIGRAVITY_OAUTH_CLIENT_SECRET",
            client_secret,
        ],
        check=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
