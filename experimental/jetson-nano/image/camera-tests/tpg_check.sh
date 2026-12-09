#!/usr/bin/env bash
# Only exercises NVIDIA's internal synthetic CSI test-pattern generator.
# Never selects a real camera or a generic /dev/video0 by assumption.
set -euo pipefail
dt=/proc/device-tree
[[ "$(tr -d '\0' < "$dt/host1x/vi/status")" == okay ]]
[[ "$(tr -d '\0' < "$dt/tegra-camera-platform/status")" == okay ]]
[[ "$(od -An -tx1 "$dt/host1x/vi/num-channels" | tr -d ' \n')" == 00000000 ]]
[[ "$(od -An -tx1 "$dt/host1x/nvcsi/num-tpg-channels" | tr -d ' \n')" == 00000001 ]]
[[ -c /dev/tegra_camera_ctrl ]]
[[ -L /sys/bus/platform/devices/54080000.vi/driver ]]
for path in "$dt/cam_i2cmux/status" "$dt/host1x/isp@54600000/status" "$dt/host1x/isp@54680000/status"; do
  [[ "$(tr -d '\0' < "$path")" == disabled ]]
done
echo "TPG_KERNEL_PREREQUISITES=PASS"
if [[ "${1:-}" == prerequisites ]]; then
  echo "TPG_MODULE=$NANO_TPG_MODULE"
  exit 0
fi
# The module must be manually loaded after the prerequisites passed.
shopt -s nullglob
devices=()
for path in /sys/class/video4linux/video*/name; do
  if grep -qi 'tpg' "$path"; then
    devices+=("/dev/$(basename "$(dirname "$path")")")
  fi
done
[[ ${#devices[@]} == 1 ]] || { echo "Expected exactly one synthetic TPG video node; found ${#devices[@]}" >&2; exit 1; }
device=${devices[0]}
echo "TPG_DEVICE=$device"
timeout -k 5 20 v4l2-ctl -d "$device" --all
timeout -k 5 20 v4l2-ctl -d "$device" --list-formats-ext
if [[ "${1:-}" == inspect ]]; then exit 0; fi
[[ $# == 0 || "$1" == capture ]] || { echo "Usage: nano-tpg-check [prerequisites|inspect|capture]" >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# R35's default VI2 completion path and RAW Bayer mode are not reliable
# on this experimental port. Use the validated internal RGB32 mode only.
timeout -k 5 30 v4l2-ctl -d "$device" --set-fmt-video=width=1920,height=1080,pixelformat=RGB4 --set-ctrl=test_pattern=2,low_latency_mode=1 --stream-mmap=4 --stream-count=12 --stream-to="$work/frames.raw"
timeout -k 5 10 v4l2-ctl -d "$device" --get-fmt-video | tee "$work/format.txt"
python3 - "$work/format.txt" "$work/frames.raw" <<'PY_CHECK'
import hashlib
import re
import sys
from array import array
from pathlib import Path
fmt=Path(sys.argv[1]).read_text()
assert re.search(r"Width/Height\s*:\s*1920/1080",fmt),fmt
assert re.search(r"Pixel Format\s*:\s*'RGB4'",fmt),fmt
stride=int(re.search(r"Bytes per Line\s*:\s*(\d+)",fmt)[1])
size=int(re.search(r"Size Image\s*:\s*(\d+)",fmt)[1])
raw=Path(sys.argv[2])
assert stride==1920*4 and size==stride*1080 and raw.stat().st_size==12*size,(stride,size,raw.stat().st_size)
hashes=[]
with raw.open('rb') as f:
    for i in range(12):
        frame=f.read(size)
        vals=array('I',frame)
        if sys.byteorder!='little':
            vals.byteswap()
        sample=set(vals[::257])
        assert len(sample)>=16 and sample.issuperset({0xff000000,0xffffffff}),f"frame {i}: missing expected color-patch variation"
        digest=hashlib.sha256(frame).hexdigest()
        hashes.append(digest)
        print(f"TPG_FRAME={i} sampled_colors={len(sample)} sha256={digest}")
assert len(set(hashes))==1,"Static generated color patches did not match between frames"
print(f"TPG_CAPTURE=PASS frames=12 bytes={raw.stat().st_size} (static RGB32 synthetic color patches; not sensor or ISP validation)")
PY_CHECK
