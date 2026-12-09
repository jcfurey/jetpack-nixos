{ lib, pkgs, kernelBundle ? ./kernel-bundle, sourceBuilt ? false }:
# Adapt a checked kernel bundle (either an ordinary source-build dependency or
# an explicitly supplied rollback bundle) to NixOS's linuxPackagesFor layout.
# Source-built kernels expose a separately prepared native-host Kbuild SDK
# without adding it to the runtime kernel/module closure.
let
  release = "5.10.216-tegra";
  moduleStdenv = pkgs.gcc13Stdenv;
  moduleCC = moduleStdenv.cc;
  prefix = moduleCC.targetPrefix or "";
  moduleSdk = import ../port/kernel-dev.nix { inherit pkgs kernelBundle; };
  moduleFlags = [
    "ARCH=arm64"
    "CROSS_COMPILE=${prefix}"
    "CC=${moduleCC}/bin/${prefix}gcc"
    "HOSTCC=${pkgs.buildPackages.gcc13}/bin/gcc"
    "HOSTCXX=${pkgs.buildPackages.gcc13}/bin/g++"
    "LD=${moduleCC.bintools}/bin/${prefix}ld"
    "AR=${moduleCC.bintools}/bin/${prefix}ar"
    "NM=${moduleCC.bintools}/bin/${prefix}nm"
    "OBJCOPY=${moduleCC.bintools}/bin/${prefix}objcopy"
    "OBJDUMP=${moduleCC.bintools}/bin/${prefix}objdump"
    "STRIP=${moduleCC.bintools}/bin/${prefix}strip"
    "READELF=${moduleCC.bintools}/bin/${prefix}readelf"
  ];
  moduleDeps = with pkgs.buildPackages; [
    gnumake bc bison flex perl python3 elfutils openssl pkg-config kmod which
    (deterministic-uname.override { modDirVersion = release; })
  ];
in
lib.makeOverridable ({ features ? {}, kernelPatches ? [], randstructSeed ? "" }:
  assert kernelPatches == [];
  assert randstructSeed == "";
  pkgs.stdenvNoCC.mkDerivation {
    pname = if sourceBuilt then "linux-tegra210-b01-source" else "linux-tegra210-b01-prebuilt";
    version = "5.10.216";
    src = kernelBundle;
    outputs = if sourceBuilt then [ "out" "modules" ] else [ "out" "modules" "dev" ];
    dontUnpack = true;
    dontFixup = true;
    installPhase = if sourceBuilt then ''
      (cd "$src"; sha256sum --quiet -c SHA256SUMS)
      mkdir -p "$out/dtbs" "$modules"
      cp "$src/Image" "$src/System.map" "$src/config" "$out/"
      cp "$src/dtb/"*.dtb "$out/dtbs/"
      cp -a "$src/lib" "$modules/"
    '' else ''
      (cd "$src"; sha256sum --quiet -c SHA256SUMS)
      mkdir -p "$out/dtbs" "$modules" "$dev"
      cp "$src/Image" "$src/System.map" "$src/config" "$out/"
      cp "$src/dtb/"*.dtb "$out/dtbs/"
      cp -a "$src/lib" "$modules/"
      cp "$src/config" "$dev/config"
    '';
    passthru = {
      inherit features kernelPatches;
      modDirVersion = "5.10.216-tegra";
      isLTS = true;
      isZen = false;
      kernelOlder = lib.versionOlder "5.10.216";
      kernelAtLeast = lib.versionAtLeast "5.10.216";
      commonMakeFlags = [];
      moduleBuildDependencies = [];
      stdenv = pkgs.stdenv;
      configfile = if builtins.isPath kernelBundle then kernelBundle + "/config" else "${kernelBundle}/config";
    } // lib.optionalAttrs sourceBuilt {
      # Separate lazy derivation: normal systems do not build/ship Kbuild,
      # source headers or a compiler just because they boot this kernel.
      dev = moduleSdk;
      moduleAbi = kernelBundle.abi;
      commonMakeFlags = moduleFlags;
      moduleBuildDependencies = moduleDeps;
      stdenv = moduleStdenv;
    };
    meta = {
      description = if sourceBuilt then "Source-built downstream Tegra210 kernel for Nano B01" else "Prebuilt downstream Tegra210 kernel for Nano B01 bring-up";
      license = lib.licenses.gpl2Only;
      platforms = [ "aarch64-linux" ];
    };
  }) {}
