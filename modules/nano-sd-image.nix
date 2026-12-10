# Legacy Nano root filesystem and optional complete regular-file SD image.
# The generic NixOS SD MBR image is NOT suitable for this board.
{ config, lib, pkgs, modulesPath, ... }:
let
  sd = config.hardware.nvidia-jetpack.nano.sdCard;
  appUUID = "409da956-d31e-4ef8-bc96-64d6d61c991a";
  templateSHA256 = "14ccafbca2a621aa3638c3794bcc79e02981061b6794b4ffa33aa9cbe3ca47a8";
  nativePkgs = import pkgs.path { system = "x86_64-linux"; };
  closure = nativePkgs.closureInfo { rootPaths = config.sdImage.storePaths; };
in {
  imports = [ (modulesPath + "/installer/sd-card/sd-image.nix") ];
  options.hardware.nvidia-jetpack.nano.sdCard = {
    bootTemplate = lib.mkOption {
      type = lib.types.nullOr (lib.types.either lib.types.path lib.types.package);
      default = null;
      description = ''
        Optional verified compressed nano26-2026.12.img.xz reference SD
        image. When supplied, expose system.build.nanoSDCardImage as a
        complete regular-file GPT image. The original Ubuntu APP data is
        not copied. Obtain the template separately and verify its license.
      '';
    };
    diskBytes = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = null;
      description = ''
        Exact target card capacity in bytes for the complete SD image, or
        null to build a compact image. The builder never writes a device.
        An exact-capacity image can be sparse but has that apparent length.
      '';
    };
    reserveMiB = lib.mkOption {
      type = lib.types.ints.positive;
      default = 2048;
      description = "Minimum APP headroom beyond the generated rootfs, in MiB.";
    };
  };
  config = lib.mkMerge [
    {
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
    (lib.mkIf (sd.bootTemplate != null) {
      hardware.nvidia-jetpack.nano.rootPartUUID = lib.mkDefault appUUID;
      assertions = [
        {
          assertion = config.hardware.nvidia-jetpack.nano.rootPartUUID == appUUID;
          message = "The pinned Nano SD boot template requires APP PARTUUID ${appUUID}.";
        }
        {
          assertion = sd.reserveMiB >= 128 && (sd.diskBytes == null || sd.diskBytes - (builtins.div sd.diskBytes 512) * 512 == 0);
          message = "Nano SD image reserve must be at least 128 MiB and diskBytes sector-aligned.";
        }
      ];
      system.build.nanoSDCardImage = nativePkgs.runCommand "nano-b01-sd-image" {
        nativeBuildInputs = with nativePkgs; [ python3 xz util-linux gptfdisk e2fsprogs.bin ];
      } ''
        set -euo pipefail
        echo "${templateSHA256}  ${sd.bootTemplate}" | sha256sum -c -
        xz -dc ${sd.bootTemplate} | dd of=template.img bs=1M conv=sparse status=none
        mkdir -p "$out"
        python3 ${../experimental/jetson-nano/image/assemble-image.py} \
          template.img ${config.system.build.nanoRootfs} "$out/nano-b01-nixos.img" \
          ${lib.optionalString (sd.diskBytes != null) (toString sd.diskBytes)} \
          --reserve-mib ${toString sd.reserveMiB} \
          --store-paths ${closure}/store-paths --registration ${closure}/registration \
          --system ${config.system.build.toplevel} --manifest "$out/manifest.json" \
          | tee "$out/validation.log"
      '';
    })
  ];
}
