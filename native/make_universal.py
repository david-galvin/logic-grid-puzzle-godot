#!/usr/bin/env python3
"""Combine Mach-O libraries for different CPUs into one, like Apple's lipo.

Usage: make_universal.py output input...
"""
import struct
import sys

ALIGN_BITS = 14

files = [open(path, "rb").read() for path in sys.argv[2:]]
header = struct.pack(">II", 0xCAFEBABE, len(files))
offset = 0
body = b""
for data in files:
    magic, cpu_type, cpu_subtype = struct.unpack("<III", data[:12])
    assert magic == 0xFEEDFACF, "not a 64-bit Mach-O file"
    size = 1 << ALIGN_BITS
    offset = (max(offset, size) + size - 1) // size * size
    header += struct.pack(">IIIII", cpu_type, cpu_subtype, offset, len(data), ALIGN_BITS)
    body = body.ljust(offset - size, b"\0") + data
    offset += len(data)
with open(sys.argv[1], "wb") as output:
    output.write(header.ljust(1 << ALIGN_BITS, b"\0") + body)
