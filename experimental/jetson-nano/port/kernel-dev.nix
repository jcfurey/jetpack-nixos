# Prepare a Kbuild SDK for the *module build machine*, not necessarily the
# machine that built the kernel. In particular, never run x86 fixdep or
# modpost binaries in an ARM64 NixOS module build.
{ pkgs, kernelBundle }:
let
  inherit (pkgs) lib;
  system = pkgs.stdenv.hostPlatform.system;
  release = "5.10.216-tegra";
  targetGcc =
    if system == "x86_64-linux" then pkgs.pkgsCross.aarch64-multiplatform.buildPackages.gcc13
    else pkgs.gcc13;
in
assert lib.assertMsg (builtins.elem system [ "x86_64-linux" "aarch64-linux" ]) "Nano Kbuild SDK requires x86_64-linux or aarch64-linux.";
pkgs.stdenvNoCC.mkDerivation {
  pname = "linux-tegra210-b01-kbuild";
  version = "5.10.216";
  src = kernelBundle.src;
  abi = kernelBundle.abi;
  inherit kernelBundle;
  nanoPatches = kernelBundle.nanoPatches;

  dontUnpack = true;
  dontFixup = true;
  strictDeps = true;
  enableParallelBuilding = true;
  hardeningDisable = [ "all" ];
  nativeBuildInputs = with pkgs; [
    gcc13
    targetGcc
    targetGcc.bintools
    binutils
    gnumake
    git
    bc
    bison
    flex
    perl
    python3
    kmod
    pkg-config
    openssl
    which
  ];
  buildInputs = with pkgs; [ openssl elfutils zlib ];

  hostCc = "${pkgs.gcc13}/bin/gcc";
  targetCc = "${targetGcc}/bin/${targetGcc.targetPrefix or ""}gcc";
  crossPrefix = targetGcc.targetPrefix or "";
  hostElfMachine = if system == "x86_64-linux" then "Advanced Micro Devices X86-64" else "AArch64";

  installPhase = ''
    runHook preInstall
    # The generated Makefile/source symlink must refer to stable store paths.
    sourceDir="$out/lib/modules/${release}/source"
    buildDir="$out/lib/modules/${release}/build"
    mkdir -p "$sourceDir" "$buildDir"
    (cd "$abi"; sha256sum --quiet -c SHA256SUMS)
    test "$(cat "$abi/kernel-image.sha256")" = "$(sha256sum "$kernelBundle/Image" | cut -d " " -f1)"
    cp -a "$src"/. "$sourceDir/"
    chmod -R u+w "$sourceDir"
    cd "$sourceDir"
    source ${./apply-kernel-patches.sh}

    # Build native host helpers from the same source and config. Do not
    # recompile the running kernel here or regenerate its Module.symvers.
    cp "$abi/.config" "$buildDir/.config"
    chmod u+w "$buildDir/.config"
    export LC_ALL=C TZ=UTC KBUILD_BUILD_USER=nixos KBUILD_BUILD_HOST=build
    jobs=''${NIX_BUILD_CORES:-1}
    if [[ "$jobs" -eq 0 ]]; then jobs=$(nproc); fi
    make -j"$jobs" ARCH=arm64 CROSS_COMPILE="$crossPrefix" \
      CC="$targetCc" HOSTCC="$hostCc" KCFLAGS=-Wno-error O="$buildDir" modules_prepare

    # Native and cross GCC 13 identify themselves differently. Guard against
    # any actual config change before restoring the exact original ABI data.
    python3 - "$abi/.config" "$buildDir/.config" <<'PY'
from pathlib import Path
import sys

def parse(path):
    result = {}
    for line in Path(path).read_text().splitlines():
        if line.startswith("CONFIG_") and "=" in line:
            key, value = line.split("=", 1)
            result[key] = value
        elif line.startswith("# CONFIG_") and line.endswith(" is not set"):
            result[line[2:-11]] = "n"
    return result

old, new = map(parse, sys.argv[1:])
delta = {k for k in old.keys() | new.keys() if old.get(k) != new.get(k)}
allowed = {"CONFIG_CC_VERSION_TEXT", "CONFIG_CC_CAN_LINK", "CONFIG_DEBUG_INFO_SPLIT", "CONFIG_GCC_PLUGINS"}
allowed |= {k for k in delta if k.startswith("CONFIG_GCC_PLUGIN_") and old.get(k, "n") == new.get(k, "n") == "n"}
assert delta <= allowed, f"Unexpected SDK config change: {sorted(delta - allowed)}"
assert old["CONFIG_GCC_VERSION"] == new["CONFIG_GCC_VERSION"]
assert old["CONFIG_MODULE_SIG"] == new["CONFIG_MODULE_SIG"] == "y"
assert old["CONFIG_MODVERSIONS"] == new["CONFIG_MODVERSIONS"] == "y"
print("SDK_TOOLCHAIN_CONFIG_COMPATIBLE=PASS")
PY

    # Restore every generated target header, exact config and Module.symvers
    # from the real kernel. Keep the native helper binaries and their
    # architecture-specific build metadata produced by modules_prepare.
    chmod -R u+w "$buildDir"
    cp -a "$abi"/. "$buildDir/"
    (cd "$buildDir"; sha256sum --quiet -c "$abi/SHA256SUMS")
    test "$(cat "$buildDir/include/config/kernel.release")" = "${release}"
    test -s "$buildDir/Module.symvers"

    for tool in scripts/basic/fixdep scripts/mod/modpost scripts/genksyms/genksyms; do
      test -x "$buildDir/$tool"
      readelf -h "$buildDir/$tool" | grep -Fq "$hostElfMachine"
    done
    test "$(readlink -f "$buildDir/source")" = "$sourceDir"
    test ! -e "$buildDir/certs/signing_key.pem"
    test ! -e "$sourceDir/certs/signing_key.pem"

    # Retain all headers (including NVIDIA driver-private headers), linker
    # scripts, Kbuild/Kconfig, licenses and scripts, but not the full driver
    # implementation. The generated build tree already contains host tools
    # and the matching target ABI data.
    for d in "$sourceDir"/arch/*; do
      if [[ -d "$d" && "''${d##*/}" != arm && "''${d##*/}" != arm64 ]]; then
        rm -rf -- "$d"
      fi
    done
    find "$sourceDir" \
      \( -path "$sourceDir/scripts" -o -path "$sourceDir/LICENSES" \) -prune -o \
      -type f ! -name '*.h' ! -name '*.lds' ! -name '*.lds.S' \
      ! -name '*.inc' ! -name 'Makefile' ! -name 'Makefile.*' \
      ! -name 'Kbuild' ! -name 'Kbuild.*' ! -name 'Kconfig' ! -name 'Kconfig.*' \
      ! -name '.scmversion' ! -name 'COPYING' ! -name 'MAINTAINERS' \
      -print0 | xargs -0 -r rm --
    find "$sourceDir" -depth -type d -empty -delete

    echo NANO_KBUILD_SDK=PASS
    runHook postInstall
  '';

  meta = {
    description = "Prepared Tegra210 external-module Kbuild SDK (host-specific tools and exact target ABI)";
    license = lib.licenses.gpl2Only;
    platforms = [ "x86_64-linux" "aarch64-linux" ];
  };
}
