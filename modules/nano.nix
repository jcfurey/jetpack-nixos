{ nanoOverlay }:
{ config, options, pkgs, lib, ... }:
let
  inherit (lib) mkIf mkMerge mkDefault mkOption mkEnableOption types;
  cfg = config.hardware.nvidia-jetpack;
  nano = cfg.nano;
  enabled = cfg.enable && cfg.som == "nano";
  image = ../experimental/jetson-nano/image;
  readOnlyNixpkgs = !(options.nixpkgs ? localSystem);
  packageSetMatches =
    (pkgs.nvidia-jetpack.socType or null) == "t210"
    && (pkgs.nvidia-jetpack.l4tMajorMinorPatchVersion or null) == "35.6.5";
  jetpack =
    assert lib.assertMsg packageSetMatches "Original Nano requires the Tegra210 package set from jetpack-nixos.lib.nixpkgsArgsFor { majorVersion = \"5\"; socType = \"t210\"; }.";
    pkgs.nvidia-jetpack;
  backendArgs = { inherit config pkgs lib; inherit (jetpack) cudaHostCC; nanoJetpack = jetpack; };
  nanoKernel =
    assert lib.assertMsg (nano.kernelBundle != null) "Set hardware.nvidia-jetpack.nano.kernelBundle to the checked Nano B01 kernel bundle.";
    import (image + "/prebuilt-kernel.nix") { inherit pkgs lib; inherit (nano) kernelBundle; };
  bundleType = types.nullOr (types.either types.path types.package);
in
{
  options.hardware.nvidia-jetpack.nano = {
    kernelBundle = mkOption {
      type = bundleType;
      default = null;
      description = ''
        Checked Linux 5.10.216-tegra ARM64 kernel bundle for the original
        P3448-0000 Nano SD module on P3449 B01, built with the pinned
        experimental/jetson-nano/port recipe. Contains Image, config,
        System.map, dtb/, lib/modules/ and SHA256SUMS.
        No kernel or boot firmware binaries are distributed by this flake.
      '';
    };
    rootPartUUID = mkOption {
      type = types.nullOr (types.strMatching "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}");
      default = null;
      description = "APP partition GPT PARTUUID to pass to the stock U-Boot kernel command line, if needed. Set to the UUID of your own SD card.";
    };
    desktop.enable = mkEnableOption "the optional, manually started ABI-compatible Xfce/LightDM desktop on the original Nano";
    usbGadget.enable = mkEnableOption "experimental Nano micro-USB ECM network gadget with interface-local DHCP";
    sensorlessCamera = {
      enable = mkEnableOption "the experimental Tegra210 VI internal test-pattern generator (no physical sensors)";
      tpgBundle = mkOption {
        type = bundleType;
        default = null;
        description = "Checksummed T210 TPG module built against the exact Nano kernel with the pinned port recipe.";
      };
    };
  };

  config = mkIf enabled (mkMerge [
    {
      assertions = [
        {
          assertion = pkgs.stdenv.hostPlatform.isAarch64 && pkgs.stdenv.buildPlatform == pkgs.stdenv.hostPlatform;
          message = "The original Nano backend requires a native aarch64-linux package build (or ARM64 emulation on the build host).";
        }
        {
          assertion = cfg.majorVersion == "5" && cfg.carrierBoard == "devkit";
          message = "Original Nano supports only the experimental R35/JetPack 5 compatibility backend on the P3450 B01 SD-card devkit.";
        }
        {
          assertion = nano.kernelBundle != null;
          message = "Original Nano requires hardware.nvidia-jetpack.nano.kernelBundle.";
        }
        {
          assertion = !nano.sensorlessCamera.enable || nano.sensorlessCamera.tpgBundle != null;
          message = "Sensorless Nano CSI testing requires nano.sensorlessCamera.tpgBundle from the matching T210 kernel build.";
        }
        {
          assertion = packageSetMatches;
          message = "Original Nano must use the pinned Tegra210 R35.6.5 package set.";
        }
        {
          assertion = !cfg.configureCuda && !(pkgs.config.cudaSupport or false);
          message = "Original Nano uses the validated explicit CUDA 11.4 toolkit; global Nixpkgs CUDA support is not supported.";
        }
        {
          assertion = !cfg.super && !cfg.maxClock && !cfg.kernel.realtime && !cfg.modesetting.enable;
          message = "Original Nano does not support the Orin super/max-clock, PREEMPT_RT or DRM modesetting options.";
        }
        {
          assertion = !cfg.firmware.autoUpdate && !cfg.firmware.fskp.enable
            && cfg.flashScriptOverrides.targetBoard == null
            && cfg.firmware.initialBootOrder == null
            && cfg.firmwarePkgsExtensions == [ ];
          message = "Original Nano retains stock R32 boot firmware; UEFI/capsule/fuse/flashing options are unsupported.";
        }
        {
          assertion = !cfg.firmware.optee.supplicant.enable && !cfg.firmware.optee.supplicant.earlyBoot.enable
            && !config.services.nvargus-daemon.enable && !config.services.nvfancontrol.enable
            && !config.services.nvpmodel.enable && !config.hardware.nvidia-container-toolkit.enable;
          message = "Original Nano does not use the upstream JetPack OP-TEE, Argus, fan, power-profile or container services.";
        }
        {
          assertion = config.boot.loader.generic-extlinux-compatible.enable && !config.boot.loader.grub.enable
            && !config.boot.loader.systemd-boot.enable && !config.boot.initrd.systemd.enable;
          message = "Original Nano requires the validated legacy extlinux boot path and scripted initrd, not UEFI/GRUB.";
        }
      ];

      hardware.nvidia-jetpack = {
        carrierBoard = mkDefault "devkit";
        configureCuda = mkDefault false;
        firmware.optee.supplicant.enable = mkDefault false;
        kernelPackagesExtension = lib.mkBefore (_: _: { });
        console.args = [ "console=ttyS0,115200n8" "console=tty0" ];
      };

      # Stock Nano CBoot/U-Boot is not UEFI. Never install capsule or flash
      # tools here, and keep the absolute extlinux paths used by old U-Boot.
      boot.loader.grub.enable = mkDefault false;
      boot.loader.systemd-boot.enable = mkDefault false;
      boot.loader.generic-extlinux-compatible.enable = mkDefault true;
      boot.loader.timeout = mkDefault 5;
      system.build.installBootLoader = lib.mkForce (pkgs.writeShellScript "install-nano-extlinux" ''
        ${config.boot.loader.generic-extlinux-compatible.populateCmd} -d /boot -c "$@"
        ${pkgs.gnused}/bin/sed -i 's|\.\./nixos/|/boot/nixos/|g' /boot/extlinux/extlinux.conf
      '');

      boot.kernelPackages = (pkgs.linuxPackagesFor nanoKernel).extend cfg.kernelPackagesExtension;
      hardware.deviceTree = {
        enable = true;
        name = "tegra210-p3448-0000-p3449-0000-b00-r35.dtb";
        dtbSource = "${nanoKernel}/dtbs";
      };
      hardware.enableAllHardware = lib.mkForce false;
      hardware.firmware = [ jetpack.firmware ];
      hardware.nvidia.enabled = lib.mkForce false;

      # The validated Tegra210 kernel lacks NF_TABLES; do not disable the
      # NixOS firewall or substitute a UEFI/newer-kernel driver.
      networking.firewall.package = mkDefault pkgs.iptables-legacy;
      boot.initrd.includeDefaultModules = false;
      boot.initrd.systemd.enable = mkDefault false;
      boot.initrd.availableKernelModules = [ "mmc_block" "usbhid" "hid_generic" ];
      boot.initrd.extraFirmwarePaths = [ "nvidia/tegra210/xusb.bin" "tegra21x_xusb_firmware" ];
      boot.kernelParams = [ "\${cbootargs}" ]
        ++ lib.optional (nano.rootPartUUID != null) "root=PARTUUID=${nano.rootPartUUID}"
        ++ [ "rw" "rootwait" "rootfstype=ext4" ]
        ++ lib.optionals cfg.console.enable cfg.console.args
        ++ [ "fbcon=map:0" "net.ifnames=0" "earlycon=uart8250,mmio32,0x70006000" "panic=10" "log_buf_len=4M" ];
      boot.kernelModules = [ "nvgpu" "r8168" "pwm_fan" ];
      boot.blacklistedKernelModules = [ "nouveau" ];
      # Enable stock thermal-fan estimator, never change protection limits.
      services.udev.extraRules = ''
        ACTION=="add|change", SUBSYSTEM=="thermal", KERNEL=="thermal_zone*", ATTR{type}=="thermal-fan-est", ATTR{mode}="enabled"
      '';
    }
    (lib.optionalAttrs (!readOnlyNixpkgs) {
      nixpkgs.hostPlatform = lib.mkOptionDefault "aarch64-linux";
      nixpkgs.overlays = lib.mkBefore [ nanoOverlay ];
      nixpkgs.config = lib.mkBefore { cudaCapabilities = [ "5.3" ]; cudaSupport = false; };
    })
    # Reuse the exact independently hardware-tested package/config recipes.
    (import (image + "/cuda11-module.nix") backendArgs)
    (import (image + "/graphics-module.nix") backendArgs)
    (import (image + "/video-module.nix") backendArgs)
    (mkIf nano.desktop.enable (import (image + "/desktop-module.nix") backendArgs))
    (mkIf nano.usbGadget.enable (import (image + "/usb-gadget-module.nix") backendArgs))
    (mkIf nano.sensorlessCamera.enable (import (image + "/camera-tpg-module.nix") (backendArgs // {
      inherit nanoKernel;
      tpgBundle = nano.sensorlessCamera.tpgBundle;
    })))
  ]);
}
