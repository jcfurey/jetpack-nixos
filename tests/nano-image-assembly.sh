#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Construct a synthetic stock-layout GPT and deterministic tiny ext4 fixture.
set -euo pipefail
export LC_ALL=C E2FSPROGS_FAKE_TIME=315532800
app_guid=409DA956-D31E-4EF8-BC96-64D6D61C991A
dtb=tegra210-p3448-0000-p3449-0000-b00-r35.dtb
features=none,has_journal,ext_attr,resize_inode,dir_index,filetype,extent,flex_bg,sparse_super,large_file,huge_file,uninit_bg,dir_nlink,extra_isize
truncate -s 64M template.img
sgdisk -o -U 11223344-5566-7788-99AA-BBCCDDEEFF00 \
  -n 1:28672:65535 -t 1:8300 -c 1:APP -u "1:$app_guid" template.img
names=(TBC RP1 EBT WB0 BPF BPF-DTB FX TOS DTB LNX EKS BMP RP4)
for i in "${!names[@]}"; do
  part=$((i+2)); start=$((2048+i*128)); end=$((start+127))
  sgdisk -a 1 -n "$part:$start:$end" -t "$part:8300" -c "$part:${names[i]}" template.img
  printf 'synthetic %s\n' "${names[i]}" | dd of=template.img bs=512 seek="$start" conv=notrunc status=none
done
mkdir -p root/boot/extlinux root/boot/test-dtbs root/nix/store
cp "$NANO_FIXTURE_SYSTEM/kernel" root/boot/kernel
cp "$NANO_FIXTURE_SYSTEM/initrd" root/boot/initrd
cp "$NANO_FIXTURE_SYSTEM/dtbs/$dtb" "root/boot/test-dtbs/$dtb"
cp -r "$NANO_FIXTURE_SYSTEM" root/nix/store/
printf '%s\n' "$NANO_FIXTURE_SYSTEM" > store-paths
printf 'synthetic registration\n' > registration
cp registration root/nix-path-registration
cat > root/boot/extlinux/extlinux.conf <<MENU
DEFAULT nixos-default
LABEL nixos-default
  LINUX /boot/kernel
  INITRD /boot/initrd
  FDT /boot/test-dtbs/$dtb
  APPEND init=$NANO_FIXTURE_SYSTEM/init \${cbootargs} root=PARTUUID=${app_guid,,}
MENU
mkroot() {
  truncate -s 64M "$1"
  mke2fs -q -F -t ext4 -O "$features" -L NIXOS_SD -U 44444444-4444-4444-8888-888888888888 \
    -E hash_seed=44444444-4444-4444-8888-888888888888 -d root "$1"
}
mkroot rootfs.ext4
assemble() {
  python3 "$NANO_ASSEMBLER" template.img rootfs.ext4 "$1" 268435456 \
    --store-paths store-paths --registration registration --system "$NANO_FIXTURE_SYSTEM" --manifest "$2"
}
assemble first.img first.json
assemble second.img second.json
cmp first.img second.img
cmp first.json second.json
echo REPEATED_ASSEMBLY_IDENTICAL=PASS
expect_failure() {
  if "$@"; then echo "expected failure: $*" >&2; exit 1; fi
}
expect_failure assemble first.img third.json
ln -s absent-target output-link
expect_failure assemble output-link link.json
test ! -e absent-target
expect_failure python3 "$NANO_ASSEMBLER" template.img rootfs.ext4 too-small.img 67108864
test ! -e too-small.img
printf '/nix/store/00000000000000000000000000000000-missing\n' > bad-store-paths
expect_failure python3 "$NANO_ASSEMBLER" template.img rootfs.ext4 bad-closure.img 268435456 --store-paths bad-store-paths
test ! -e bad-closure.img
printf 'incorrect registration\n' > bad-registration
expect_failure python3 "$NANO_ASSEMBLER" template.img rootfs.ext4 bad-registration.img 268435456 --registration bad-registration
test ! -e bad-registration.img
cp template.img bad-template.img
sgdisk -u 1:00000000-0000-0000-0000-000000000002 bad-template.img
expect_failure python3 "$NANO_ASSEMBLER" bad-template.img rootfs.ext4 bad-template-output.img 268435456
test ! -e bad-template-output.img
echo NANO_IMAGE_ASSEMBLY_TEST=PASS
