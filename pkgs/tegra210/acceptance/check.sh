#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
usage() {
  echo "Usage: nano-acceptance [--core|--full|--list]"
  echo "Run sequential bounded checks on an original Nano as a video-group user."
  echo "Core: compute, CUDA compiler, inference, headless graphics and split CUDA scope."
  echo "Full: core plus synthetic video and optional C++/Python framework checks."
  echo "No display server, camera, root privileges, firmware or boot changes."
}
mode=${1:---core}
if (( $# > 1 )); then usage >&2; exit 2; fi
case "$mode" in
  --help|-h) usage; exit 0 ;;
  --list)
    printf '%s\n' system-health cuda-driver cuda-compiler nvrtc cuda-libraries inference-sdk tensorrt egl vulkan vulkan-render saxpy cuda-scope
    printf '%s\n' 'Full adds:' video pycuda opencv-cpp onnx-cpp numpy-native framework-python
    exit 0 ;;
  --core|--full) ;;
  *) usage >&2; exit 2 ;;
esac
if (( EUID == 0 )); then
  echo "Use an ordinary video-group user, not root." >&2; exit 1
fi
if ! tr '\0' '\n' </proc/device-tree/compatible | grep -qx nvidia,tegra210; then
  echo "This hardware acceptance suite requires the original Tegra210 Nano." >&2; exit 1
fi
if ! id -nG | tr ' ' '\n' | grep -qx video; then
  echo "The local user must be in the video group." >&2; exit 1
fi
ulimit -c 0
# Avoid caller-provided ICDs or library paths masking failures. Individual
# vendor compatibility tests own their precisely scoped search paths.
unset DISPLAY WAYLAND_DISPLAY LD_LIBRARY_PATH CUDA_HOME CUDA_PATH
unset VK_DRIVER_FILES VK_ICD_FILENAMES VK_ADD_DRIVER_FILES
unset __EGL_VENDOR_LIBRARY_FILENAMES __EGL_VENDOR_LIBRARY_DIRS
export CUDA_CACHE_DISABLE=1 __GL_SHADER_DISK_CACHE=0
export LC_ALL=C
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
declare -a passed=() failed=()
run_check() {
  local name=$1 limit=$2 rc
  shift 2
  printf '\n===== %s =====\n' "$name"
  if timeout -k 10 "$limit" "$@"; then
    passed+=("$name")
    printf 'ACCEPTANCE %s PASS\n' "$name"
  else
    rc=$?
    failed+=("$name:$rc")
    printf 'ACCEPTANCE %s FAIL exit=%s\n' "$name" "$rc"
  fi
}
health() {
  timeout 30 systemctl is-system-running --wait &&
    [[ $(systemctl --failed --no-legend | wc -l) -eq 0 ]] &&
    [[ $(cat /proc/sys/kernel/tainted) -eq 0 ]]
}
if ! health; then
  echo "ACCEPTANCE system-health FAIL (preflight)" >&2
  exit 1
fi
echo "ACCEPTANCE system-health PASS (preflight)"
run_check cuda-driver 180 nano-cuda11-check
run_check cuda-compiler 240 nano-cuda11-compile-check
run_check nvrtc 180 nano-cuda11-check --nvrtc "$NANO_ACCEPTANCE_NVRTC"
run_check cuda-libraries 180 nano-cuda11-libs-check
run_check inference-sdk 240 nano-inference-dev-check
run_check tensorrt 300 nano-tensorrt-check
run_check egl 240 nano-egl-check
run_check vulkan 180 nano-vulkan-check
run_check vulkan-render 180 nano-vulkan-render-check
run_check saxpy 90 saxpy
run_check cuda-scope 180 nano-cuda-scope-check
if [[ $mode == --full ]]; then
  run_check video 600 nano-video-check all
  run_check pycuda 240 nano-pycuda-check
  run_check opencv-cpp 120 nano-opencv-cuda-check
  run_check onnx-cpp 180 nano-onnxruntime-cuda-check
  run_check numpy-native 180 nano-numpy-compat-check
  run_check framework-python 240 nano-framework-python-check
fi
if health; then
  echo 'ACCEPTANCE system-health PASS (postflight)'
else
  failed+=("system-health:1")
fi
printf '\nACCEPTANCE_SUMMARY passed=%s failed=%s mode=%s\n' "${#passed[@]}" "${#failed[@]}" "$mode"
if (( ${#failed[@]} )); then
  printf 'FAILED %s\n' "${failed[@]}"
  exit 1
fi
echo NANO_ACCEPTANCE=PASS
