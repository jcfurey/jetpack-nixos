{ lib, pkgs, kernelBundle ? ./kernel-bundle, sourceBuilt ? false }:
# Adapt a checked kernel bundle (either an ordinary source-build dependency or
# an explicitly supplied rollback bundle) to NixOS's linuxPackagesFor layout.
# The dev output currently carries the configuration, not a general Kbuild SDK.
lib.makeOverridable ({ features ? {}, kernelPatches ? [], randstructSeed ? "" }:
  assert kernelPatches == [];
  assert randstructSeed == "";
  pkgs.stdenvNoCC.mkDerivation {
    pname = if sourceBuilt then "linux-tegra210-b01-source" else "linux-tegra210-b01-prebuilt";
    version = "5.10.216";
    src = kernelBundle;
    outputs = [ "out" "modules" "dev" ];
    dontUnpack = true;
    dontFixup = true;
    installPhase = ''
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
    };
    meta = {
      description = "Prebuilt downstream Tegra210 kernel for Nano B01 bring-up";
      license = lib.licenses.gpl2Only;
      platforms = [ "aarch64-linux" ];
    };
  }) {}
