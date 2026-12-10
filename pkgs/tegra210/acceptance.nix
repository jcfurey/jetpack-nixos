# Hardware-only acceptance suite. Tests run sequentially as the ordinary
# video-group user; no module loading, firmware operations, or services.
{ pkgs, cuda11, inference, graphics, video, frameworks, frameworkBindings }:
let
  scopeCheck = pkgs.callPackage ./cuda-scope-check { };
  pycudaCheck = pkgs.callPackage ./pycuda-check.nix { };
in pkgs.writeShellApplication {
  name = "nano-acceptance";
  runtimeInputs = [
    pkgs.coreutils pkgs.gnugrep pkgs.systemd
    cuda11.smokeTest cuda11.compilerTest inference.libsCheck
    inference.devCheck inference.trtCheck graphics.eglCheck
    graphics.vulkanCheck graphics.renderCheck video.check
    scopeCheck pkgs.cudaPackages.saxpy pycudaCheck
    frameworks.opencvTest frameworks.onnxTest
    frameworkBindings.numpyCheck frameworkBindings.combinedCheck
  ];
  text = ''
    export NANO_ACCEPTANCE_NVRTC=${cuda11.toolkit}/lib/libnvrtc.so.11.2
    exec ${pkgs.bash}/bin/bash ${./acceptance/check.sh} "$@"
  '';
}
