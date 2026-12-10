# Original Nano uses exactly the board-tested R35.6.5 stack. Do not select
# the standard R35.7/R36/R39 scopes or advertise arbitrary CUDA packages.
{ pkgs, cudaHostCC, cudaHostCC10, pybind11Src, kernelBundleFor }:
let
  inherit (pkgs) lib;
  image = ../../experimental/jetson-nano/image;
  cuda11 = import (image + "/cuda11.nix") { inherit pkgs lib cudaHostCC; };
  inference = import (image + "/inference.nix") { inherit pkgs lib cuda11; };
  graphics = import (image + "/graphics.nix") { inherit pkgs lib cuda11; };
  video = import (image + "/video.nix") { inherit pkgs lib cuda11 graphics; };
  display = import (image + "/display.nix") { inherit pkgs lib cuda11 graphics; };
  desktop = import (image + "/desktop.nix") { inherit pkgs lib cuda11 graphics display; };
  wayland = import (image + "/wayland.nix") { inherit pkgs lib cuda11 graphics; };
  frameworks = import ./frameworks { inherit pkgs; gcc10 = cudaHostCC10; };
  frameworkBindings = import ./frameworks/bindings.nix { inherit pkgs frameworks pybind11Src; };
  acceptance = import ./acceptance.nix { inherit pkgs cuda11 inference graphics video frameworks frameworkBindings; };
  camera = import (image + "/camera.nix") { inherit pkgs lib cuda11 graphics video; };
in
{
  inherit cudaHostCC cuda11 inference graphics video display desktop camera wayland frameworks frameworkBindings acceptance kernelBundleFor;
  socType = "t210";
  gpuDriver = "nvgpu";
  cudaCapabilities = [ "5.3" ];
  cudaPackages = pkgs.cudaPackages;
  # Optional explicit framework variants; no global library or compiler
  # changes for the known-good board package set.
  cudaMajorMinorVersion = "11.4";
  # JetPack compatibility major, not an official NVIDIA JetPack release
  # supporting Tegra210. The exact component versions are recorded below.
  jetpackMajorMinorPatchVersion = "5";
  l4tMajorMinorPatchVersion = "35.6.5";
  cudaMajorMinorPatchVersion = "11.4.315";
  firmware = import (image + "/firmware.nix") { inherit pkgs lib; };
}
