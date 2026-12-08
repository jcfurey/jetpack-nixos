{ lib
, stdenvNoCC
, gcc13
, crossGcc
, gnumake
, git
, bc
, bison
, flex
, perl
, python3
, kmod
, pkg-config
, openssl
, elfutils
, zlib
, cpio
, which
, kernelSource
, r32Source
, nanoPatches
}:

# First milestone: reproduce the board-tested upstream kernel build as an
# independently usable bundle. A separate NixOS kernelPackages integration
# will follow once the baseline is verified, without changing other SoMs.
stdenvNoCC.mkDerivation {
  pname = "jetson-nano-b01-kernel";
  version = "5.10.216";
  src = kernelSource;

  nativeBuildInputs = [
    gcc13 crossGcc crossGcc.bintools gnumake git bc bison flex perl python3
    kmod pkg-config cpio which openssl
  ];
  # Host programs (e.g. scripts/sign-file) use these libraries; the kernel
  # and its modules do not link the host libraries.
  buildInputs = [ openssl elfutils zlib ];

  inherit r32Source nanoPatches;
  hostCc = "${gcc13}/bin/gcc";
  targetCc = "${crossGcc}/bin/${crossGcc.targetPrefix}gcc";
  crossPrefix = crossGcc.targetPrefix;

  strictDeps = true;
  enableParallelBuilding = true;
  hardeningDisable = [ "all" ];
  # Modules have ARM64 ELF headers and are stripped by target kbuild tools.
  dontFixup = true;

  buildPhase = ''
    runHook preBuild
    source ${./build-kernel.sh}
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -a "$NANO_OUTPUT_DIR"/. "$out/"
    runHook postInstall
  '';

  meta = {
    description = "Experimental Jetson Nano 4GB B01 downstream 5.10 kernel, modules and device trees";
    license = lib.licenses.gpl2Only;
    platforms = [ "x86_64-linux" ];
  };
}
