# Opt-in Tegra210 UDRM bridge and manually started, bounded Weston.
{ pkgs, lib, nanoJetpack, ... }:
let
  inherit (nanoJetpack) wayland;
in {
  hardware.deviceTree.overlays = [{
    name = "nano-tegra-udrm";
    filter = "tegra210-p3448-0000-p3449-0000-b00-r35.dtb";
    dtsFile = ./wayland-tests/tegra210-udrm.dtso;
  }];
  boot.kernelModules = [ "tegra-udrm" ];
  boot.extraModprobeConfig = ''
    options tegra-udrm modeset=1
  '';
  # No global libdrm replacement or automatic compositor start.
  environment.systemPackages = [ wayland.tools ];
}
