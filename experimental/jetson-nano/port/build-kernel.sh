# Sourced by the Nix build phase. No network access, hardware access or writes
# outside the build directory/output. Baseline recipe follows the GPL-licensed
# kernel sources/patches in igsova/jetson-nano-ubuntu-26 and its MIT build script.
set -eo pipefail
release=5.10.216-tegra
src="$PWD"
kbuild="$NIX_BUILD_TOP/kbuild"
NANO_OUTPUT_DIR="$NIX_BUILD_TOP/kernel-output"
mkdir -p "$kbuild" "$NANO_OUTPUT_DIR/dtb"
export LC_ALL=C TZ=UTC KBUILD_BUILD_USER=nixos KBUILD_BUILD_HOST=build
export KBUILD_BUILD_TIMESTAMP="$(date -u -d "@${SOURCE_DATE_EPOCH:-1}")"

# Match the reference's ordering and omit its abandoned diagnostic series.
patches=("$nanoPatches"/0*.patch)
[[ ${#patches[@]} -eq 27 ]]
for patch in "${patches[@]}"; do
  git apply --whitespace=nowarn "$patch"
done
: > .scmversion
# Nix does not provide /usr/bin/env or /bin/bash inside build sandboxes.
patchShebangs --build scripts

make_k() {
  make -C "$src" ARCH=arm64 CROSS_COMPILE="$crossPrefix" \
    CC="$targetCc" HOSTCC="$hostCc" O="$kbuild" KCFLAGS=-Wno-error "$@"
}
jobs=${NIX_BUILD_CORES:-1}
if [[ "$jobs" -eq 0 ]]; then jobs=$(nproc); fi

make_k tegra_defconfig
"$src/scripts/kconfig/merge_config.sh" -m -O "$kbuild" "$kbuild/.config" \
  "$nanoPatches/kernel-config.fragment"
make_k olddefconfig
while IFS= read -r line; do
  grep -qxF -- "$line" "$kbuild/.config" || {
    printf 'Required reference kernel setting missing: %s\n' "$line" >&2
    exit 1
  }
done < <(grep -E '^(CONFIG_|# CONFIG_[A-Z0-9_]+ is not set$)' "$nanoPatches/kernel-config.fragment")

# The reference builds prepare separately to avoid a race in R35's overlays.
make_k -j"$jobs" prepare
[[ $(cat "$kbuild/include/config/kernel.release") == "$release" ]]
make_k -j"$jobs" Image
make_k -j"$jobs" modules
make_k -j"$jobs" scripts_dtc
make_k INSTALL_MOD_PATH="$NANO_OUTPUT_DIR" INSTALL_MOD_STRIP=1 modules_install
rm -f "$NANO_OUTPUT_DIR/lib/modules/$release/build" "$NANO_OUTPUT_DIR/lib/modules/$release/source"

for module in nvgpu nvmap r8168 r8188eu; do
  [[ -n $(find "$NANO_OUTPUT_DIR/lib/modules/$release" -name "$module.ko" -print -quit) ]]
done
modinfo -F vermagic "$(find "$NANO_OUTPUT_DIR/lib/modules/$release" -name nvgpu.ko -print -quit)" | grep -q "^$release "

# Compile the R32 Nano B01 device tree with the R35 bindings expected by the
# patched kernel. Both reference variants are preserved, the first is default.
for variant in r35 r35-gpu-smmu; do
  name=tegra210-p3448-0000-p3449-0000-b00-$variant
  "$hostCc" -E -nostdinc -undef -D__DTS__ -DLINUX_VERSION=510 -x assembler-with-cpp \
    -fmacro-prefix-map="$r32Source/"=linux-tegra-4.9/ \
    -fmacro-prefix-map="$nanoPatches/"=patches/jp5/ \
    -I "$r32Source/nvidia/platform/t210/porg/kernel-dts" \
    -I "$r32Source/nvidia/platform/t210/common/kernel-dts" \
    -I "$r32Source/nvidia/soc/t210/kernel-dts" \
    -I "$r32Source/nvidia/soc/tegra/kernel-include" \
    -I "$r32Source/nvidia/platform/tegra/common/kernel-dts" \
    -I "$r32Source/include" -I "$r32Source/nvidia/include" -I "$nanoPatches" \
    "$nanoPatches/$name.dts" > "$kbuild/$name.pre.dts"
  "$kbuild/scripts/dtc/dtc" -I dts -O dtb -@ -o "$NANO_OUTPUT_DIR/dtb/$name.dtb" "$kbuild/$name.pre.dts"
  # The stock B01 boot firmware passes trained EMC data through this phandle.
  emc_phandle=$("$kbuild/scripts/dtc/dtc" -I dtb -O dts "$NANO_OUTPUT_DIR/dtb/$name.dtb" 2>/dev/null |
    awk '/^\texternal-memory-controller@7001b000 \{/ { p = 1 }
         p && /^\t\tphandle = / && !v { v = $3 } END { print v }')
  [[ "$emc_phandle" == '<0x21>;' ]]
done

cp "$kbuild/arch/arm64/boot/Image" "$NANO_OUTPUT_DIR/Image"
cp "$kbuild/.config" "$NANO_OUTPUT_DIR/config"
cp "$kbuild/System.map" "$NANO_OUTPUT_DIR/System.map"
python3 - "$NANO_OUTPUT_DIR" <<'PY'
import struct, sys
from pathlib import Path
root = Path(sys.argv[1])
assert (root / 'Image').read_bytes()[56:60] == b'ARMd', 'Not an ARM64 kernel Image'
for dtb in (root / 'dtb').glob('*.dtb'):
    data = dtb.read_bytes()
    magic, size = struct.unpack('>II', data[:8])
    assert magic == 0xd00dfeed and size == len(data), dtb
    assert b'nvidia,p3449-0000-b00+p3448-0000-b00' in data, dtb
PY
(cd "$NANO_OUTPUT_DIR"; find . -type f ! -name SHA256SUMS.tmp -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS.tmp; mv SHA256SUMS.tmp SHA256SUMS)
