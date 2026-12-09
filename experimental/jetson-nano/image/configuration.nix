{ config, pkgs, lib, modulesPath, ... }:
let
  nanoKernel = import ./prebuilt-kernel.nix { inherit lib pkgs; };
  nanoFirmware = import ./firmware.nix { inherit lib pkgs; };
  dtbName = "tegra210-p3448-0000-p3449-0000-b00-r35.dtb";
in {
  imports = [ (modulesPath + "/installer/sd-card/sd-image.nix") ./cuda11-module.nix ./graphics-module.nix ./video-module.nix ];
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

  # Attempt USB device mode with a single ECM link (the 5.10 board port has not
  # tested the UDC on hardware). This is optional: failure must not block boot,
  # serial console, or Ethernet. The host can assign its USB interface .100.
  networking.interfaces.usb0 = {
    useDHCP = false;
    ipv4.addresses = [{ address = "192.168.55.1"; prefixLength = 24; }];
  };
  # Give the directly connected host its usual 192.168.55.100/24 address;
  # provide no route or DNS and bind solely to usb0, not the LAN.
  services.dnsmasq = {
    enable = true;
    resolveLocalQueries = false;
    settings = {
      interface = "usb0";
      bind-dynamic = true;
      port = 0;
      dhcp-range = "192.168.55.100,192.168.55.110,255.255.255.0,1h";
      dhcp-option = [ "3" "6" ];
    };
  };
  networking.firewall.interfaces.usb0.allowedUDPPorts = [ 67 ];
  systemd.services.nano-usb-gadget = {
    description = "Nano micro-USB ECM network gadget (experimental)";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-modules-load.service" ];
    serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
    path = [ pkgs.kmod pkgs.coreutils pkgs.util-linux pkgs.iproute2 ];
    script = ''
      modprobe libcomposite || true
      mountpoint -q /sys/kernel/config || mount -t configfs configfs /sys/kernel/config
      udc="$(ls /sys/class/udc | head -n1)"
      if [ -z "$udc" ]; then echo "No USB UDC; using physical Ethernet/console"; exit 0; fi
      g=/sys/kernel/config/usb_gadget/nano-nixos
      mkdir -p "$g"
      cd "$g"
      if [ -s UDC ] && [ -n "$(cat UDC)" ]; then exit 0; fi
      # Use Linux Foundation's conventional USB Ethernet gadget defaults.
      echo 0x1d6b > idVendor
      echo 0x0104 > idProduct
      mkdir -p strings/0x409 configs/c.1/strings/0x409 functions/ecm.usb0
      echo NixOS > strings/0x409/manufacturer
      echo 'Jetson Nano NixOS ECM' > strings/0x409/product
      echo 'ECM' > configs/c.1/strings/0x409/configuration
      echo 02:4e:41:4e:4f:01 > functions/ecm.usb0/dev_addr
      echo 02:4e:41:4e:4f:02 > functions/ecm.usb0/host_addr
      [ -e configs/c.1/ecm.usb0 ] || ln -s functions/ecm.usb0 configs/c.1/ecm.usb0
      echo "$udc" > UDC
      ip link set usb0 up
      ip address replace 192.168.55.1/24 dev usb0
    '';
  };
}
