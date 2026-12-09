#!/usr/bin/env python3
"""Tegra210-only compatibility correction for the exact L4T R35.6.5 encoder.

The H.264 initializer skips auxiliary surface allocation for the T210
architecture selector (zero), but both parameter serialization and the
T210-specific buffer registration path require those surfaces. Restore
the existing checked allocation routine on T210 instead of suppressing
its consumers. The allocation routine's normal error handling remains
intact. This is a target-specific compatibility repair.

Apply to the original vendor ELF before Nix ELF relocation. Reject any
other release or unexpected instruction; never modify an installed library
in place. The Nix build applies this only to its private output copy.
"""
import hashlib
from pathlib import Path
import sys

EXPECTED = "53b813730b1ba9f2e3f9e79b73e7448a66db5bddd4fcbeaa7a19ddc75e6b5b5b"
# Restore the existing checked allocator on the Nano-only path.
PATCHES = (
    (0xa21c, bytes.fromhex("40ffff34"), bytes.fromhex("1f2003d5")),
)

def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: patch-h264-t210.py PATH_TO_PRIVATE_LIB_COPY")
    p = Path(sys.argv[1])
    data = bytearray(p.read_bytes())
    actual = hashlib.sha256(data).hexdigest()
    if actual != EXPECTED:
        raise SystemExit(f"Unexpected libnvvideo.so digest: {actual}")
    for off, old, new in PATCHES:
        if bytes(data[off:off+len(old)]) != old:
            raise SystemExit("Unexpected instruction in pinned encoder")
        data[off:off+len(old)] = new
    p.write_bytes(data)
    print("T210_H264_COMPAT_PATCH=PASS")

if __name__ == "__main__":
    main()
