# Optional root filesystem image for the legacy Nano stock SD-card layout.
# The generic NixOS SD MBR image is NOT suitable for this board.
{ config, lib, pkgs, modulesPath, ... }:
{
  imports = [ (modulesPath + "/installer/sd-card/sd-image.nix") ];
  assertions = [{
    assertion = config.hardware.nvidia-jetpack.enable && config.hardware.nvidia-jetpack.som == "nano";
    message = "nixosModules.nanoSDImage is only for the original Nano backend.";
  }];
  sdImage = {
    compressImage = false;
    expandOnBoot = false;
    rootVolumeLabel = "NIXOS_SD";
    rootFilesystemCreator = ../experimental/jetson-nano/image/make-ext4-fs-nano.nix;
    populateFirmwareCommands = "";
    populateRootCommands = ''
      mkdir -p ./files/boot
      ${config.boot.loader.generic-extlinux-compatible.populateCmd} -c ${config.system.build.toplevel} -d ./files/boot
      sed -i 's|\.\./nixos/|/boot/nixos/|g' ./files/boot/extlinux/extlinux.conf
    '';
  };
  fileSystems."/".autoResize = true;
  fileSystems."/boot/firmware" = lib.mkForce {
    device = "none";
    fsType = "none";
    options = [ "noauto" "nofail" ];
  };
  system.build.nanoRootfs = config.sdImage.rootFilesystemImage;
}
