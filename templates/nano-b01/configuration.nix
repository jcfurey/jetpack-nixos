{ lib, pkgs, ... }:
let
  keyFile = ./nano-port.pub;
  passwordFile = ./console-password.hash;
  templateFile = ./nano26-2026.12.img.xz;
  # Explicit private inputs. Never put the private SSH key in this directory.
  key = lib.removeSuffix "\n" (builtins.readFile keyFile);
  hash = lib.removeSuffix "\n" (builtins.readFile passwordFile);
in {
  nixpkgs.hostPlatform = "aarch64-linux";
  nixpkgs.config.allowUnfree = true;
  hardware.nvidia-jetpack = {
    enable = true;
    som = "nano";
    carrierBoard = "devkit";
    majorVersion = "5";
    nano = {
      # Native x86_64 cross-built kernel; ARM64 userspace can be
      # built natively, remotely or with temporary user-mode emulation.
      # Change this to aarch64-linux when building entirely on ARM64.
      kernelBuildPlatform = "x86_64-linux";
      rootPartUUID = "409da956-d31e-4ef8-bc96-64d6d61c991a";
      usbGadget.enable = true;
      # Optional: the pinned compressed reference boot template.
      sdCard.bootTemplate = if builtins.pathExists templateFile then templateFile else null;
      # For a full-size image, set sdCard.diskBytes to the card's exact
      # capacity. Default is compact with 2 GiB additional APP space.
    };
  };
  assertions = [
    {
      assertion = builtins.pathExists keyFile && key != "" && !(lib.hasInfix "\n" key);
      message = "Supply your own one-line SSH public key in nano-port.pub.";
    }
    {
      assertion = builtins.pathExists passwordFile && lib.hasPrefix "$" hash && !(lib.hasInfix "\n" hash);
      message = "Supply a unique local password hash in console-password.hash.";
    }
  ];
  networking.hostName = "jetson-nano";
  networking.useDHCP = true;
  networking.firewall.allowedTCPPorts = [ 22 ];
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  users.users.jetson = {
    isNormalUser = true;
    extraGroups = [ "wheel" "video" "dialout" ];
    initialHashedPassword = hash;
    openssh.authorizedKeys.keys = [ key ];
  };
  security.sudo.wheelNeedsPassword = true;
  environment.systemPackages = with pkgs; [ pciutils usbutils ethtool iproute2 ];
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  documentation.enable = false;
  documentation.nixos.enable = false;
  services.udisks2.enable = false;
  services.getty.autologinUser = null;
  system.stateVersion = "26.05";
}
