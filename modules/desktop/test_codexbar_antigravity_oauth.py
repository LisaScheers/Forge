from __future__ import annotations

import importlib.util
import os
import struct
import unittest
from pathlib import Path

MODULE_PATH = Path(
    os.environ.get(
        "EXTRACTOR_PATH",
        str(Path(__file__).with_name("codexbar-antigravity-oauth.py")),
    )
)
SPEC = importlib.util.spec_from_file_location("codexbar_antigravity_oauth", MODULE_PATH)
assert SPEC is not None and SPEC.loader is not None
MOD = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)


def _encode_adrp(pc: int, target: int, reg: int) -> int:
    delta_pages = (target >> 12) - (pc >> 12)
    imm = delta_pages & 0x1FFFFF
    immlo = imm & 3
    immhi = (imm >> 2) & 0x7FFFF
    return 0x90000000 | (immlo << 29) | (immhi << 5) | reg


def _encode_add(rn: int, rd: int, imm12: int) -> int:
    return 0x91000000 | ((imm12 & 0xFFF) << 10) | (rn << 5) | rd


def _encode_movz(rd: int, imm16: int) -> int:
    return 0xD2800000 | ((imm16 & 0xFFFF) << 5) | rd


def _encode_stp(rt: int, rt2: int, rn: int, index: int) -> int:
    return 0xA9000000 | ((index & 0x7F) << 15) | (rt2 << 10) | (rn << 5) | rt


def _build_arm64_macho(pairs: list[tuple[bytes, bytes, int, int, int]]) -> bytes:
    """Build a minimal ARM64 Mach-O binary containing encoded OAuth pairs."""
    header_size = 32
    segment_cmd_size = 72 + 80
    text_offset = 0x1000
    rodata_offset = 0x2000

    rodata = bytearray()
    string_offsets: list[tuple[int, int, int, int]] = []
    for cid, csec, _, _, _ in pairs:
        cid_off = rodata_offset + len(rodata)
        rodata.extend(cid)
        sec_off = rodata_offset + len(rodata)
        rodata.extend(csec)
        string_offsets.append((cid_off, len(cid), sec_off, len(csec)))

    code = bytearray()
    for (_, _, ptr_reg, len_reg, base_reg), (cid_off, cid_len, sec_off, sec_len) in zip(
        pairs, string_offsets
    ):
        pc = text_offset + len(code)
        code.extend(
            struct.pack(
                "<4I",
                _encode_adrp(pc, cid_off, ptr_reg),
                _encode_add(ptr_reg, ptr_reg, cid_off & 0xFFF),
                _encode_movz(len_reg, cid_len),
                _encode_stp(ptr_reg, len_reg, base_reg, 0),
            )
        )
        pc = text_offset + len(code)
        code.extend(
            struct.pack(
                "<4I",
                _encode_adrp(pc, sec_off, ptr_reg),
                _encode_add(ptr_reg, ptr_reg, sec_off & 0xFFF),
                _encode_movz(len_reg, sec_len),
                _encode_stp(ptr_reg, len_reg, base_reg, 2),
            )
        )

    total_size = rodata_offset + len(rodata)
    image = bytearray(total_size)
    struct.pack_into(
        "<8I",
        image,
        0,
        MOD.MH_MAGIC_64,
        MOD.CPU_TYPE_ARM64,
        0,
        2,
        1,
        segment_cmd_size,
        0,
        0,
    )
    struct.pack_into(
        "<2I16s4Q4I",
        image,
        header_size,
        MOD.LC_SEGMENT_64,
        segment_cmd_size,
        b"__TEXT".ljust(16, b"\x00"),
        0,
        total_size,
        0,
        total_size,
        5,
        5,
        1,
        0,
    )
    struct.pack_into(
        "<16s16s2Q8I",
        image,
        header_size + 72,
        b"__text".ljust(16, b"\x00"),
        b"__TEXT".ljust(16, b"\x00"),
        text_offset,
        len(code),
        text_offset,
        2,
        0,
        0,
        0,
        0,
        0,
        0,
    )
    image[text_offset : text_offset + len(code)] = code
    image[rodata_offset : rodata_offset + len(rodata)] = rodata
    return bytes(image)


class ExtractArm64OAuthClientTest(unittest.TestCase):
    def test_prefers_consumer_client_across_register_allocations(self) -> None:
        other_id = b"884354919052-otherclient00000000000000000000.apps.googleusercontent.com"
        other_secret = ("GOCSPX" + "-" + "1" * 28).encode("ascii")
        consumer_id = MOD.CONSUMER_CLIENT_ID.encode("ascii")
        consumer_secret = ("GOCSPX" + "-" + "2" * 28).encode("ascii")

        macho = _build_arm64_macho(
            [
                (other_id, other_secret, 1, 2, 0),
                (consumer_id, consumer_secret, 4, 5, 3),
            ]
        )
        self.assertEqual(
            MOD.extract_arm64_oauth_client(macho),
            (MOD.CONSUMER_CLIENT_ID, consumer_secret.decode("ascii")),
        )

    def test_falls_back_to_first_valid_pair(self) -> None:
        other_id = b"884354919052-otherclient00000000000000000000.apps.googleusercontent.com"
        other_secret = ("GOCSPX" + "-" + "a" * 28).encode("ascii")

        macho = _build_arm64_macho([(other_id, other_secret, 7, 8, 6)])
        self.assertEqual(
            MOD.extract_arm64_oauth_client(macho),
            (other_id.decode("ascii"), other_secret.decode("ascii")),
        )

    def test_rejects_non_macho(self) -> None:
        self.assertIsNone(MOD.extract_arm64_oauth_client(b"not a macho binary"))


if __name__ == "__main__":
    unittest.main()
