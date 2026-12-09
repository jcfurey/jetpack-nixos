#!/usr/bin/env bash
# Independent baseline build with an installed/local GNU/Linux cross toolchain.
# Only writes to a new, explicitly selected working directory. Caller supplies
# the kernel source, R32 device-tree source and patch directory from flake.lock.
set -euo pipefail
if [[ $# -ne 4 ]]; then
  echo "Usage: $0 KERNEL_SOURCE R32_SOURCE PATCH_DIR NEW_WORK_DIR" >&2
  exit 2
fi
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
kernelSource=$(realpath "$1")
if [[ -e "$kernelSource/.git" ]]; then
  echo "Supply the locked kernel source archive, not a Git worktree." >&2
  exit 2
fi
export r32Source=$(realpath "$2") nanoPatches=$(realpath "$3")
export nanoPatchScript="$here/apply-kernel-patches.sh"
work=$(realpath -m "$4")
if [[ -e "$work" ]]; then
  echo "Refusing to overwrite existing work directory: $work" >&2
  exit 2
fi
export hostCc=$(command -v "${HOST_CC:-gcc-13}")
export targetCc=$(command -v "${TARGET_CC:-aarch64-linux-gnu-gcc-13}")
export crossPrefix=${CROSS_COMPILE_PREFIX:-aarch64-linux-gnu-}
export NIX_BUILD_TOP="$work" NIX_BUILD_CORES=${JOBS:-8} SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-1725667200}
# Make a writable copy, never modify the pinned input.
mkdir -p "$work"
cp -a --reflink=auto "$kernelSource" "$work/src"
chmod -R u+w "$work/src"
# Avoid git apply looking for a Git worktree in a parent directory; source
# archives do not have a .git directory. Do not use this script on a .git worktree.
if [[ ! -e "$work/src/.git" ]]; then git -C "$work/src" init -q; fi
patchShebangs() { :; }
cd "$work/src"
source "$here/build-kernel.sh" 2>&1 | tee "$work/build.log"
