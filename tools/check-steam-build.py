#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>

"""Identify the Steam executable used to develop the TR7 filesystem hook."""

import argparse
import hashlib
from pathlib import Path
import struct


STEAM_SHA256 = "a1ed2cd21b03764935f3a12f9be89b6ff3d0d5d2849caefe2e15282ca0b2731e"

# Virtual addresses in build 251820 with its preferred base of 0x00400000.
# These are instruction sites inside the archive initializer in ModLoader.
ARCHIVE_ANCHORS = {
    "archive initializer": (0x0045C670, "a0 b4 9d 15 01 84 c0"),
    "disk filesystem load": (0x0045C691, "8b 0d c0 58 0e 01"),
    "archive filesystem store": (0x0045C6AA, "a3 bc 58 0e 01"),
}


def text_section(image):
    pe_offset, = struct.unpack_from("<I", image, 0x3C)
    if image[:2] != b"MZ" or image[pe_offset:pe_offset + 4] != b"PE\0\0":
        raise ValueError("expected a Windows PE executable")
    coff_offset = pe_offset + 4
    machine, section_count = struct.unpack_from("<HH", image, coff_offset)
    optional_size, = struct.unpack_from("<H", image, coff_offset + 16)
    optional_offset = coff_offset + 20
    magic, = struct.unpack_from("<H", image, optional_offset)
    image_base, = struct.unpack_from("<I", image, optional_offset + 28)
    if machine != 0x14C or magic != 0x10B:
        raise ValueError("expected a 32-bit x86 executable")

    sections_offset = optional_offset + optional_size
    for section_index in range(section_count):
        offset = sections_offset + section_index * 40
        name, virtual_size, rva, raw_size, raw_offset = struct.unpack_from(
            "<8sIIII", image, offset
        )
        if name.rstrip(b"\0") == b".text":
            size = min(virtual_size, raw_size)
            if raw_offset + size > len(image):
                raise ValueError("truncated PE code section")
            return image_base + rva, image[raw_offset:raw_offset + size]

    raise ValueError("PE executable has no .text section")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path, help="Steam installation's trl.exe")
    args = parser.parse_args()
    try:
        image = args.executable.read_bytes()
        digest = hashlib.sha256(image).hexdigest()
        if digest != STEAM_SHA256:
            raise ValueError(f"unsupported executable SHA-256 {digest}")

        code_address, code = text_section(image)
        for name, (address, expected_hex) in ARCHIVE_ANCHORS.items():
            expected = bytes.fromhex(expected_hex)
            offset = address - code_address
            if offset < 0 or code[offset:offset + len(expected)] != expected:
                raise ValueError(f"{name} differs at {address:#010x}")
    except (OSError, ValueError, struct.error) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")

    print("Steam build 251820 verified")
    for name, (address, _) in ARCHIVE_ANCHORS.items():
        print(f"  {address:#010x}  {name}")


if __name__ == "__main__":
    main()
