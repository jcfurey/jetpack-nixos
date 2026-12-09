{ lib, pkgs, kernelBundle ? ./kernel-bundle }:
# The kernel bundle has already been cross-compiled and verified on the host.
# Repackaging avoids a second, expensive emulated kernel compilation. It is
# sufficient for an initial boot with in-tree modules; no external modules yet.
lib.makeOverridable ({ features ? {}, kernelPatches ? [], randstructSeed ? "" }:
  assert kernelPatches == [];
  assert randstructSeed == "";
  pkgs.stdenvNoCC.mkDerivation {
    pname = "linux-tegra210-b01-prebuilt";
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
