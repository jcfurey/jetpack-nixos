# Optional desktop test configuration. The stable nano-b01 flake output
# remains headless. This legacy Xorg is not an enabled production desktop.
{ config, pkgs, lib, cudaHostCC, ... }@args:
let
  cuda11 = args.nanoJetpack.cuda11 or (import ./cuda11.nix { inherit lib pkgs cudaHostCC; });
  graphics = args.nanoJetpack.graphics or (import ./graphics.nix { inherit lib pkgs cuda11; });
  display = args.nanoJetpack.display or (import ./display.nix { inherit lib pkgs cuda11 graphics; });
  desktop = args.nanoJetpack.desktop or (import ./desktop.nix { inherit lib pkgs cuda11 graphics display; });
in {
  services.xserver = {
    enable = true;
    autorun = false;
    enableTCP = false;
    videoDrivers = lib.mkForce [];
    excludePackages = [ pkgs.xorg-server.out pkgs.xf86-input-evdev.out ];
    displayManager = {
      # Pin only the server command. Use NixOS's standard PAM, logind and
      # LightDM session wrapper, rather than a custom login or autologin.
      xserverBin = lib.mkForce "${desktop.launcher}/bin/nano-xorg-desktop";
      xserverArgs = lib.mkForce [];
      lightdm = {
        enable = true;
        # Tegra210's legacy tegradc framebuffer is a real graphical output,
        # but logind does not mark it master-of-seat (no DRM card). Allow
        # LightDM to start on seat0 even with CanGraphical=no. Keep logind,
        # normal seat/input management, PAM and Xauthority enabled.
        extraConfig = "logind-check-graphical = false";
      };
    };
    desktopManager.xfce = {
      enable = true;
      enableScreensaver = false;
      enableWaylandSession = false;
    };
  };
  services.displayManager = {
    autoLogin.enable = false;
    defaultSession = "xfce";
  };
  # Retain a manual, bounded desktop test. Start only after checking power.
  systemd.defaultUnit = lib.mkForce "multi-user.target";
  systemd.services.display-manager = {
    wantedBy = lib.mkForce [];
    serviceConfig = {
      Restart = lib.mkForce "no";
      RuntimeMaxSec = "5min";
      TimeoutStopSec = "20s";
      LimitCORE = 0;
    };
  };
  # Do not inherit incompatible modern X input modules into the selected
  # server. The packaged Xorg reads only the explicit module/config paths.
  services.libinput.enable = lib.mkForce false;
  # Preserve the headless port's removable-storage policy.
  services.udisks2.enable = lib.mkForce false;
  # The Nano audio drivers are a later milestone. Avoid extra audio
  # services and unsupported hardware probing in the first desktop test.
  services.pipewire.enable = lib.mkForce false;
  services.pulseaudio.enable = lib.mkForce false;
  environment.xfce.excludePackages = with pkgs; [ parole ristretto xfce4-screenshooter ];
  environment.systemPackages = [ display.tools desktop.check desktop.powerStatus ];
}
