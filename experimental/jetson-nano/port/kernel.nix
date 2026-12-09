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

# Build the board-tested Tegra210 kernel on the selected build architecture.
# The main module reuses the checksummed bundle; the optional TPG output is
# built against the very same prepared Kbuild and Module.symvers.
stdenvNoCC.mkDerivation {
  pname = "jetson-nano-b01-kernel";
  version = "5.10.216";
  src = kernelSource;
  outputs = [ "out" "tpg" "abi" ];

  nativeBuildInputs = [
    gcc13 crossGcc crossGcc.bintools gnumake git bc bison flex perl python3
    kmod pkg-config cpio which openssl
  ];
  # Host programs (e.g. scripts/sign-file) use these libraries; the kernel
  # and its modules do not link the host libraries.
  buildInputs = [ openssl elfutils zlib ];

  inherit r32Source nanoPatches;
  nanoPatchScript = ./apply-kernel-patches.sh;
  hostCc = "${gcc13}/bin/gcc";
  targetCc = "${crossGcc}/bin/${crossGcc.targetPrefix or ""}gcc";
  crossPrefix = crossGcc.targetPrefix or "";

  strictDeps = true;
  enableParallelBuilding = true;
  hardeningDisable = [ "all" ];
  # Modules have ARM64 ELF headers and are stripped by target kbuild tools.
  dontFixup = true;

  buildPhase = ''
    runHook preBuild
    source ${./build-kernel.sh}
    # Compile the optional separate T210 implementation before discarding
    # the build tree. No module is loaded or installed in the base bundle.
    CROSS_COMPILE_PREFIX="$crossPrefix" TARGET_CC="$targetCc" HOST_CC="$hostCc" \
      bash ${./build-tpg-t210.sh} "$src" "$kbuild" "$NIX_BUILD_TOP/tpg-build"
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -a "$NANO_OUTPUT_DIR"/. "$out/"
    mkdir -p "$tpg"
    cp "$NIX_BUILD_TOP/tpg-build/nvhost-vi-tpg-t210.ko" "$tpg/"
    (cd "$tpg"; sha256sum nvhost-vi-tpg-t210.ko > SHA256SUMS)

    # Preserve target ABI data from this exact Kbuild. No compiled host
    # tools, source/build paths in .cmd files, or private signing keys.
    mkdir -p "$abi/include" "$abi/arch/arm64/include" "$abi/scripts"
    cp "$kbuild/.config" "$kbuild/Module.symvers" "$abi/"
    cp -a "$kbuild/include/generated" "$kbuild/include/config" "$abi/include/"
    cp -a "$kbuild/arch/arm64/include/generated" "$abi/arch/arm64/include/"
    cp "$kbuild/scripts/module.lds" "$abi/scripts/"
    if [ -f "$kbuild/arch/arm64/kernel/ftrace-mod.o" ]; then
      install -Dm444 "$kbuild/arch/arm64/kernel/ftrace-mod.o" "$abi/arch/arm64/kernel/ftrace-mod.o"
    fi
    find "$abi" -type f \( -name "*.cmd" -o -name "*.d" \) -delete
    sha256sum "$NANO_OUTPUT_DIR/Image" | cut -d " " -f1 > "$abi/kernel-image.sha256"
    (cd "$abi"; find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS)
    runHook postInstall
  '';

  meta = {
    description = "Experimental Jetson Nano 4GB B01 downstream 5.10 kernel, modules and device trees";
    license = lib.licenses.gpl2Only;
    platforms = [ "x86_64-linux" "aarch64-linux" ];
  };
}
