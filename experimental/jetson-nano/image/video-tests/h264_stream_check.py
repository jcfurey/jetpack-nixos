#!/usr/bin/env python3
"""Check the profile and slice types of a normal Annex-B H.264 test stream."""
import collections
import re
import sys
from pathlib import Path


def ue(bits, start):
    first = start
    while start < len(bits) and bits[start] == "0":
        start += 1
    zeros = start - first
    end = start + zeros + 1
    if start == len(bits) or end > len(bits):
        raise ValueError("truncated slice header")
    return int(bits[start:end], 2) - 1, end


def main():
    path, profile = sys.argv[1:]
    expected = {"high": 100, "baseline": 66, "baseline-intra": 66, "main": 77}[profile]
    profiles = set()
    types = collections.Counter()
    for nal in re.split(rb"\x00\x00(?:\x00)?\x01", Path(path).read_bytes()):
        if len(nal) < 2:
            continue
        kind = nal[0] & 31
        if kind == 7:
            profiles.add(nal[1])
        if kind in (1, 5):
            rbsp = nal[1:].replace(b"\x00\x00\x03", b"\x00\x00")
            bits = "".join(f"{b:08b}" for b in rbsp[:16])
            _, offset = ue(bits, 0)
            typ, _ = ue(bits, offset)
            types[("P", "B", "I", "SP", "SI")[typ % 5]] += 1
    print(f"H264_STREAM_PROFILE_IDS={sorted(profiles)} SLICE_COUNTS={dict(types)}")
    ok = profiles == {expected} and types["I"] > 0
    if profile == "baseline-intra":
        ok = ok and types["P"] == 0 and types["B"] == 0
    else:
        ok = ok and types["P"] > 0
    print("H264_STREAM_CHECK=" + ("PASS" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
