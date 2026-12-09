{ pkgs, lib, cudaHostCC, ... }:
let
  cuda11 = import ./cuda11.nix { inherit pkgs lib cudaHostCC; };
  graphics = import ./graphics.nix { inherit pkgs lib cuda11; };
in {
  # The compute driver remains the primary NixOS graphics package. Add the
  # R35 graphics vendor libraries and ICD manifests to the same driver link.
  hardware.graphics.extraPackages = [ graphics.driver ];
  environment.systemPackages = [
    pkgs.libglvnd pkgs.vulkan-loader pkgs.vulkan-tools
    graphics.eglCheck graphics.vulkanCheck graphics.renderCheck
  ];
  # Tegra's display controller is accessed even by headless Vulkan/EGL.
  # Restrict these nodes to the existing video group; leave GPU debugging,
  # scheduler, camera and codec device permissions unchanged.
  services.udev.extraRules = ''
    ACTION=="add|change", KERNEL=="tegra_dc_0|tegra_dc_1|tegra_dc_ctrl", GROUP="video", MODE="0660"
  '';
}
