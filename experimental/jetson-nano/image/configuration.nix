{ config, pkgs, lib, modulesPath, ... }:
let
  nanoKernel = import ./prebuilt-kernel.nix { inherit lib pkgs; };
  nanoFirmware = import ./firmware.nix { inherit lib pkgs; };
  dtbName = "tegra210-p3448-0000-p3449-0000-b00-r35.dtb";
in {
  imports = [ (modulesPath + "/installer/sd-card/sd-image.nix") ./cuda11-module.nix ./graphics-module.nix ./video-module.nix ./usb-gadget-module.nix ];
  nixpkgs.hostPlatform = "aarch64-linux";
  nixpkgs.config.allowUnfree = true;
  system.stateVersion = "26.05";
  networking.hostName = "jetson-nano";
  networking.useDHCP = true;
  networking.firewall.allowedTCPPorts = [ 22 ];
  # The vendor 5.10 kernel has xtables but no NF_TABLES; keep the firewall.
  networking.firewall.package = pkgs.iptables-legacy;

  # NixOS generic extlinux boot generation management, not UEFI/GRUB.
  boot.loader.grub.enable = false;
  boot.loader.generic-extlinux-compatible.enable = true;
  boot.loader.timeout = 5;
  # Preserve absolute paths when installing subsequent NixOS generations too.
  system.build.installBootLoader = lib.mkForce (pkgs.writeShellScript "install-nano-extlinux" ''
    ${config.boot.loader.generic-extlinux-compatible.populateCmd} -d /boot -c "$@"
    ${pkgs.gnused}/bin/sed -i 's|\.\./nixos/|/boot/nixos/|g' /boot/extlinux/extlinux.conf
  '');
  boot.kernelPackages = pkgs.linuxPackagesFor nanoKernel;
  hardware.deviceTree.enable = true;
  hardware.deviceTree.name = dtbName;
  hardware.deviceTree.dtbSource = "${nanoKernel}/dtbs";
  hardware.enableAllHardware = lib.mkForce false;
  hardware.firmware = [ nanoFirmware ];

  boot.initrd.includeDefaultModules = false;
  boot.initrd.systemd.enable = false;
  boot.initrd.availableKernelModules = [ "mmc_block" "usbhid" "hid_generic" ];
  boot.initrd.extraFirmwarePaths = [ "nvidia/tegra210/xusb.bin" "tegra21x_xusb_firmware" ];
  boot.kernelParams = [
    "\${cbootargs}" "root=PARTUUID=409da956-d31e-4ef8-bc96-64d6d61c991a"
    "rw" "rootwait" "rootfstype=ext4" "console=ttyS0,115200n8" "console=tty0"
    "fbcon=map:0" "net.ifnames=0" "earlycon=uart8250,mmio32,0x70006000"
    "panic=10" "log_buf_len=4M"
  ];
  boot.kernelModules = [ "nvgpu" "r8168" "pwm_fan" ];
  boot.blacklistedKernelModules = [ "nouveau" ];
  # In the reference port, the 5.10 fan-estimator driver doesn't enable its
  # thermal zone automatically. Restore stock thermal control on every boot.
  services.udev.extraRules = ''
    ACTION=="add|change", SUBSYSTEM=="thermal", KERNEL=="thermal_zone*", ATTR{type}=="thermal-fan-est", ATTR{mode}="enabled"
  '';

  sdImage.compressImage = false;
  sdImage.expandOnBoot = false;
  fileSystems."/".autoResize = true; # APP already spans the card.
  sdImage.populateFirmwareCommands = "";
  # We build only the ext4 root partition, not NixOS's generic non-Tegra MBR image.
  sdImage.rootVolumeLabel = "NIXOS_SD";
  sdImage.rootFilesystemCreator = ./make-ext4-fs-nano.nix;
  sdImage.populateRootCommands = ''
    mkdir -p ./files/boot
    ${config.boot.loader.generic-extlinux-compatible.populateCmd} -c ${config.system.build.toplevel} -d ./files/boot
    # Older U-Boot is least surprising with absolute paths in EXTlinux.
    sed -i 's|\.\./nixos/|/boot/nixos/|g' ./files/boot/extlinux/extlinux.conf
  '';
  fileSystems."/boot/firmware" = lib.mkForce {
    device = "none";
    fsType = "none";
    options = [ "noauto" "nofail" ];
  };

  services.openssh = {
    enable = true;
    settings = { PasswordAuthentication = false; KbdInteractiveAuthentication = false; PermitRootLogin = "no"; };
  };
  users.users.jetson = {
    isNormalUser = true;
    extraGroups = [ "wheel" "video" "dialout" ];
    initialHashedPassword = lib.removeSuffix "\n" (builtins.readFile ./console-password.hash);
    openssh.authorizedKeys.keys = [ (lib.removeSuffix "\n" (builtins.readFile ./nano-port.pub)) ];
  };
  security.sudo.wheelNeedsPassword = true;
  environment.systemPackages = with pkgs; [ pciutils usbutils ethtool iproute2 ];
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  documentation.enable = false;
  documentation.nixos.enable = false;
  services.udisks2.enable = false;
  services.getty.autologinUser = null;

}
