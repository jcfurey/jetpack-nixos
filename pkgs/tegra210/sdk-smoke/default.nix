# Example for config.boot.kernelPackages.callPackage. No auto-loading,
# device register access, or modification of the kernel signature policy.
{ lib, stdenv, kernel, kernelModuleMakeFlags }:
assert lib.assertMsg (kernel ? moduleAbi) "The Nano SDK smoke module requires the source-built kernel, not a legacy bundle override.";
stdenv.mkDerivation {
  pname = "nano-sdk-smoke";
  version = "1";
  src = ./src;
  nativeBuildInputs = kernel.moduleBuildDependencies;
  hardeningDisable = [ "all" ];
  dontStrip = true;
  dontFixup = true;
  # Debug sections contain SDK store paths; keep them out of the runtime
  # closure while preserving module relocations and symbol-version records.
  disallowedReferences = [ kernel.dev ];

  buildPhase = ''
    runHook preBuild
    make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build \
      M="$PWD" ${lib.escapeShellArgs kernelModuleMakeFlags} modules
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    "$STRIP" --strip-debug nano_sdk_smoke.ko
    install -Dm444 nano_sdk_smoke.ko "$out/lib/modules/${kernel.modDirVersion}/extra/nano_sdk_smoke.ko"
    runHook postInstall
  '';
  meta = {
    description = "Inert external module for testing the prepared Nano kernel SDK";
    license = lib.licenses.gpl2Only;
    platforms = [ "aarch64-linux" ];
  };
}
