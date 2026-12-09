#!/usr/bin/env bash
# Build the existing NVIDIA Tegra210-specific pattern-generator source against
# the exact prepared kernel tree from the reference build. No module loading.
set -euo pipefail
if [[ $# != 3 ]]; then
  echo "Usage: $0 PATCHED_KERNEL_SOURCE PREPARED_KBUILD NEW_OUTPUT_DIRECTORY" >&2
  exit 2
fi
src=$(realpath "$1")
kbuild=$(realpath "$2")
out=$(realpath -m "$3")
[[ ! -e "$out" ]] || { echo "Output directory already exists" >&2; exit 2; }
release=$(cat "$kbuild/include/config/kernel.release")
[[ "$release" == 5.10.216-tegra ]]
grep -qx CONFIG_ARCH_TEGRA_210_SOC=y "$kbuild/.config"
grep -qx CONFIG_VIDEO_TEGRA_VI_TPG=m "$kbuild/.config"
[[ -s "$kbuild/Module.symvers" ]]
mkdir "$out"
cp "$src/nvidia/drivers/media/platform/tegra/tpg/tpg_t21x.c" "$out/"
# The multi-SoC defconfig otherwise selects the T186 implementation for
# nvhost-vi-tpg. Compile the existing T210 source under a distinct name,
# and reject non-T210 machines or missing VI/CSI initialization.
python3 - "$out/tpg_t21x.c" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text()
assert s.count('#include <linux/debugfs.h>') == 1
s=s.replace('#include <linux/debugfs.h>', '#include <linux/debugfs.h>\n#include <linux/of.h>')
anchor='\tdev_info(mc_csi->dev, "%s\\n", __func__);\n\tmc_vi->csi = mc_csi;'
assert s.count(anchor)==1
s=s.replace(anchor, '\tif (!of_machine_is_compatible("nvidia,tegra210") ||\n\t    !mc_csi || !mc_vi || !tegra_vi_get() ||\n\t    !mc_csi->dev || !mc_vi->dev)\n\t\treturn -ENODEV;\n\n'+anchor)
p.write_text(s)
PY
cat > "$out/Makefile" <<'MAKE'
obj-m := nvhost-vi-tpg-t210.o
nvhost-vi-tpg-t210-y := tpg_t21x.o
ccflags-y += -I$(srctree)/nvidia/include
ccflags-y += -I$(srctree)/nvidia/drivers/video/tegra/host
ccflags-y += -I$(srctree)/nvidia/drivers/media/platform/tegra
MAKE
make -C "$src" O="$kbuild" ARCH=arm64 \
  CROSS_COMPILE="${CROSS_COMPILE_PREFIX:-aarch64-linux-gnu-}" \
  CC="${TARGET_CC:-aarch64-linux-gnu-gcc-13}" HOSTCC="${HOST_CC:-gcc-13}" \
  KCFLAGS=-Wno-error M="$out" modules
modinfo -F vermagic "$out/nvhost-vi-tpg-t210.ko" | grep -q "^$release "
readelf -h "$out/nvhost-vi-tpg-t210.ko" | grep -q AArch64
echo "T210_TPG_MODULE_BUILD=PASS"
