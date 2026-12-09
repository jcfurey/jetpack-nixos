#!/usr/bin/env bash
# Deterministic synthetic video, independent software decoder reference.
set -euo pipefail
ulimit -c 0
mode=${1:-all}
case "$mode" in base|h264|all) ;; *) echo "Usage: nano-video-check [base|h264|all]" >&2; exit 2;; esac
rel=r35
[[ $(id -u) != 0 ]] || { echo "Run as ordinary video-group user" >&2; exit 1; }
work=$(mktemp -d)
trap 'if [[ ${NANO_VIDEO_KEEP:-0} == 1 ]]; then echo "VIDEO_RECORD=$work"; else rm -rf "$work"; fi' EXIT
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
case "${NANO_VIDEO_TEST_SIZE:-720p}" in
  480p) width=640 height=480 ;;
  720p) width=1280 height=720 ;;
  1080p) width=1920 height=1080 ;;
  *) echo "NANO_VIDEO_TEST_SIZE must be 480p, 720p or 1080p" >&2; exit 2 ;;
esac
frames=12
h264_intra=0
case "${NANO_VIDEO_H264_PROFILE:-high}" in
  high) h264_profile=4 ;;
  baseline-intra) h264_profile=0; h264_intra=1 ;;
  baseline) h264_profile=0 ;;
  main) h264_profile=2 ;;
  *) echo "NANO_VIDEO_H264_PROFILE must be high, baseline-intra, baseline or main" >&2; exit 2 ;;
esac
h264_preset=${NANO_VIDEO_H264_PRESET:-4}
case "$h264_preset" in 0|1|2|3|4) ;; *) echo "NANO_VIDEO_H264_PRESET must be 0-4" >&2; exit 2;; esac
# The target's fast presets have produced corrupt P-frame luma in Baseline
# and Main. Default to the validated SlowPreset; don't hide failed variants.
echo "VIDEO_TEST_SIZE=${width}x${height} FRAMES=$frames H264_PROFILE=${NANO_VIDEO_H264_PROFILE:-high} PRESET=$h264_preset"
caps="video/x-raw,format=I420,width=$width,height=$height,framerate=30/1,colorimetry=bt601"
unset DISPLAY WAYLAND_DISPLAY LD_LIBRARY_PATH LD_PRELOAD GST_PLUGIN_PATH GST_PLUGIN_PATH_1_0 GST_PLUGIN_SYSTEM_PATH GST_PLUGIN_SYSTEM_PATH_1_0
sw() {
  env GST_PLUGIN_PATH_1_0= GST_PLUGIN_SYSTEM_PATH_1_0="$NANO_GST_SYSTEM_PATH" \
      GST_REGISTRY="$work/sw.registry" timeout -k 10 180 gst-launch-1.0 -q "$@"
}
engine_time() {
  local engine=$1 d
  for d in /sys/bus/platform/devices/*."$engine"; do
    if [[ -r $d/power/runtime_active_time ]]; then cat "$d/power/runtime_active_time"; return; fi
  done
  echo -
}
run_nv() {
  local name=$1 engine=$2; shift 2
  local before after rc=0 root allowed trace
  root=$NANO_VIDEO_R35_ROOT; allowed=$root:$NANO_VIDEO_R35_ALLOWED
  before=$(engine_time "$engine")
  # Trace only library loading, never media contents.
  NANO_VIDEO_REGISTRY="$work/$rel.registry" LD_DEBUG=libs LD_DEBUG_OUTPUT="$work/ld-$name" \
     timeout -k 10 180 "nano-$rel-video" gst-launch-1.0 --no-fault -q "$@" > "$work/$name.log" 2>&1 || rc=$?
  after=$(engine_time "$engine")
  cat "$work/$name.log"
  echo "$rel/$name GST_EXIT=$rc ENGINE=$engine BEFORE=$before AFTER=$after"
  (( rc == 0 )) || return "$rc"
  if [[ $before =~ ^[0-9]+$ && $after =~ ^[0-9]+$ ]]; then
    echo "$rel/$name ENGINE_ACTIVE_DELTA_MS=$((after-before))"
    (( after>before )) || { echo "No $engine activity" >&2; return 1; }
  else
    echo "Cannot read $engine counter" >&2; return 1
  fi
  python3 -I "$here/library_check.py" "$work/ld-$name" "$allowed" "$engine"
}
compare() {
  local name=$1 format=$2 want=$3 got=$4 psnr=$5
  echo "===== $rel/$name frame correctness ====="
  python3 -I "$here/frame_check.py" "$format" "$width" "$height" "$want" "$got" "$psnr" "$frames"
}
rawsource=(filesrc location="$work/source.raw" ! rawvideoparse format=i420 width="$width" height="$height" framerate=30/1 ! "$caps")
sw videotestsrc num-buffers="$frames" pattern=smpte horizontal-speed=8 ! "$caps" ! filesink location="$work/source.raw"
encode() {
  local codec=$1
  local -a encoder_flags=()
  if [[ $codec == h264 ]]; then
    encoder_flags=(profile="$h264_profile" preset-level="$h264_preset")
    if (( h264_intra )); then encoder_flags+=(iframeinterval=1 idrinterval=1); fi
  fi
  run_nv "$rel-enc-$codec" nvenc "${rawsource[@]}" ! nvvidconv ! 'video/x-raw(memory:NVMM),format=I420' ! "nvv4l2${codec}enc" bitrate=8000000 "${encoder_flags[@]}" ! "video/x-$codec,stream-format=byte-stream" ! filesink location="$work/$rel-enc.$codec"
  if [[ $codec == h264 ]]; then
    python3 -I "$here/h264_stream_check.py" "$work/$rel-enc.$codec" "${NANO_VIDEO_H264_PROFILE:-high}"
  fi
  sw filesrc location="$work/$rel-enc.$codec" ! "${codec}parse" ! "avdec_$codec" ! video/x-raw,format=I420 ! filesink location="$work/$rel-enc-$codec.raw"
  compare "ENCODE_$codec" I420 "$work/source.raw" "$work/$rel-enc-$codec.raw" 30
  echo "R35_ENCODE_${codec^^}=PASS"
}
if [[ $mode != h264 ]]; then
  # Generate independent H.264/H.265 input bitstreams on CPU.
  sw "${rawsource[@]}" ! x264enc speed-preset=ultrafast bitrate=8000 key-int-max=12 ! 'video/x-h264,stream-format=byte-stream' ! filesink location="$work/source.h264"
  sw "${rawsource[@]}" ! x265enc speed-preset=ultrafast bitrate=8000 key-int-max=12 ! 'video/x-h265,stream-format=byte-stream' ! filesink location="$work/source.h265"
  for codec in h264 h265; do
    sw filesrc location="$work/source.$codec" ! "${codec}parse" ! "avdec_$codec" ! video/x-raw,format=I420 ! filesink location="$work/ref-$codec.raw"
  done
  sw "${rawsource[@]}" ! jpegenc quality=90 ! filesink location="$work/source.mjpg"
  sw filesrc location="$work/source.mjpg" ! jpegparse ! jpegdec ! video/x-raw,format=I420 ! filesink location="$work/ref-jpeg.raw"
  echo "===== R35 elements ====="
  for element in nvvidconv nvv4l2decoder nvv4l2h264enc nvv4l2h265enc nvjpegdec; do
    NANO_VIDEO_REGISTRY="$work/$rel.registry" timeout -k 10 180 nano-r35-video gst-inspect-1.0 "$element" > "$work/$rel-$element.inspect"
    grep -E '^(  Long-name|  Filename)' "$work/$rel-$element.inspect"
  done
  run_nv "$rel-vic" vic "${rawsource[@]}" ! nvvidconv ! 'video/x-raw(memory:NVMM),format=NV12' ! nvvidconv ! video/x-raw,format=I420 ! filesink location="$work/$rel-vic.raw"
  compare VIC I420 "$work/source.raw" "$work/$rel-vic.raw" 40
  echo R35_VIC=PASS
  for codec in h264 h265; do
    run_nv "$rel-dec-$codec" nvdec filesrc location="$work/source.$codec" ! "${codec}parse" ! nvv4l2decoder ! nvvidconv ! video/x-raw,format=I420 ! filesink location="$work/$rel-dec-$codec.raw"
    compare "DECODE_$codec" I420 "$work/ref-$codec.raw" "$work/$rel-dec-$codec.raw" 30
    echo "R35_DECODE_${codec^^}=PASS"
  done
  encode h265
  run_nv "$rel-jpeg" nvjpg filesrc location="$work/source.mjpg" ! jpegparse ! nvjpegdec ! video/x-raw,format=I420 ! filesink location="$work/$rel-jpeg.raw"
  compare JPEG I420 "$work/ref-jpeg.raw" "$work/$rel-jpeg.raw" 40
  echo R35_JPEG=PASS
  echo R35_BASE_CHECK=PASS
fi
if [[ $mode != base ]]; then encode h264; fi
if [[ $mode == all ]]; then echo VIDEO_CHECK=PASS; fi
