#!/usr/bin/env python3
"""Confirm NVIDIA media/driver libraries and the actual V4L2 codec plugin were loaded."""
import glob
import os
import re
import sys
prefix, roots, engine = sys.argv[1:]
roots = [os.path.realpath(p) + "/" for p in roots.split(":")]
seen = set()
for log in glob.glob(prefix + ".*"):
    with open(log, errors="replace") as stream:
        for line in stream:
            m = re.search(r"calling init:\s+(/\S+)", line)
            if m:
                path = os.path.realpath(m.group(1))
                name = os.path.basename(path)
                if re.match(r"lib(nv|cuda|cudart|tegrav4l2|v4l2_nv|gstnv|EGL_nvidia|GLX_nvidia|GLES.*_nvidia)", name):
                    seen.add(path)
bad = [p for p in sorted(seen) if not any(p.startswith(root) for root in roots)]
for p in sorted(seen):
    print("VIDEO_LIB=" + p)
if not seen:
    bad.append("no NVIDIA libraries mapped")
if engine in {"nvenc", "nvdec"} and not any("libv4l2_nvvideocodec.so" in p for p in seen):
    bad.append("NVIDIA V4L2 codec plugin not loaded")
print("VIDEO_LIB_MIX=" + ("FAIL " + " ".join(bad) if bad else "PASS"))
sys.exit(bool(bad))
