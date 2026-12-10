# Evaluation only: the dummy bundle must never be built as a bootable kernel.
# Hardware builds use the checked output from experimental/jetson-nano/port.
{ self, nixpkgs, pkgs }:
let
  inherit (nixpkgs) lib;
  nanoArgs = self.lib.nixpkgsArgsFor { majorVersion = "5"; socType = "t210"; };
  kernelBundle = pkgs.emptyDirectory;
  common = {
    hardware.nvidia-jetpack = {
      enable = true;
      som = "nano";
      nano = { inherit kernelBundle; rootPartUUID = "10000000-0000-0000-0000-000000000001"; };
    };
    fileSystems."/" = { device = lib.mkDefault "/dev/disk/by-partuuid/10000000-0000-0000-0000-000000000001"; fsType = "ext4"; };
    system.stateVersion = lib.trivial.release;
    boot.zfs.forceImportRoot = false;
  };
  nativePkgs = import nixpkgs {
    system = "aarch64-linux";
    inherit (nanoArgs) overlays;
    config = nanoArgs.config // { allowUnfree = true; };
  };
  mk = extra: nixpkgs.lib.nixosSystem {
    modules = [ self.nixosModules.default common { nixpkgs.config.allowUnfree = true; } ] ++ extra;
  };
  base = mk [ ];
  desktop = mk [{ hardware.nvidia-jetpack.nano.desktop.enable = true; }];
  wayland = mk [{ hardware.nvidia-jetpack.nano.wayland.enable = true; }];
  usb = mk [{ hardware.nvidia-jetpack.nano.usbGadget.enable = true; }];
  tpg = mk [{ hardware.nvidia-jetpack.nano.sensorlessCamera = { enable = true; tpgBundle = kernelBundle; }; }];
  image = mk [ self.nixosModules.nanoSDImage ];
  # Evaluation only: a real image requires the licensed, SHA-pinned archive.
  dummyTemplate = pkgs.writeText "nano-test-boot-template" "not a boot image";
  completeImage = mk [
    self.nixosModules.nanoSDImage
    {
      hardware.nvidia-jetpack.nano = {
        rootPartUUID = lib.mkForce "409da956-d31e-4ef8-bc96-64d6d61c991a";
        sdCard.bootTemplate = dummyTemplate;
        acceptance.enable = true;
        wayland.enable = true;
      };
    }
  ];
  sourceSelector = {
    hardware.nvidia-jetpack.nano = {
      kernelBundle = lib.mkForce null;
      kernelBuildPlatform = "x86_64-linux";
    };
  };
  source = mk [ sourceSelector ];
  sourceTpg = mk [ sourceSelector { hardware.nvidia-jetpack.nano.sensorlessCamera.enable = true; } ];
  sourceSdkTest = mk [ sourceSelector ({ config, ... }: {
    boot.extraModulePackages = [
      (config.boot.kernelPackages.callPackage ../pkgs/tegra210/sdk-smoke { })
    ];
  }) ];
  sourceKernel = source.config.boot.kernelPackages.kernel;
  sourceNative = mk [{ hardware.nvidia-jetpack.nano.kernelBundle = lib.mkForce null; }];
  shared = nixpkgs.lib.nixosSystem {
    modules = [ self.nixosModules.default common nixpkgs.nixosModules.readOnlyPkgs { nixpkgs.pkgs = nativePkgs; } ];
  };
  baseConfig = base.config;
  dtb = "tegra210-p3448-0000-p3449-0000-b00-r35.dtb";
  noFlash = c: lib.all (name: !(builtins.hasAttr name c.system.build)) [
    "flashScript"
    "initrdFlashScript"
    "legacyFlashScript"
    "fuseScript"
    "uefiCapsuleUpdate"
    "signedFirmware"
  ];
  cudaEnabled = mk [{ hardware.nvidia-jetpack.configureCuda = true; }];
  cudaShared = nixpkgs.lib.nixosSystem {
    modules = [ self.nixosModules.default common nixpkgs.nixosModules.readOnlyPkgs
      { nixpkgs.pkgs = import nixpkgs {
          system = "aarch64-linux";
          inherit (nanoArgs) overlays;
          config = nanoArgs.config // { allowUnfree = true; cudaSupport = true; };
        };
        hardware.nvidia-jetpack.configureCuda = true;
      } ];
  };
  cudaScope = nativePkgs.cudaPackages;
  safe = c:
    noFlash c
    && !(c.systemd.services ? setup-jetson-efi-variables)
    && !(c.systemd.services ? firmware-update)
    && !(c.systemd.services ? tee-supplicant)
    && c.boot.loader.generic-extlinux-compatible.enable
    && !c.boot.loader.systemd-boot.enable
    && !c.boot.loader.grub.enable
    && c.hardware.deviceTree.name == dtb;
  bad = extra: !(builtins.tryEval (mk extra).config.system.build.toplevel.drvPath).success;
in
assert self.lib.socTypeForSom "nano" == "t210";
assert self.lib.socTypeForSom "orin-nano" == "t234";
assert self.lib.socs.t210.cudaCapability == "5.3";
assert nanoArgs.config.cudaCapabilities == [ "5.3" ] && !nanoArgs.config.cudaSupport && !nanoArgs.config.cudaForwardCompat;
assert !baseConfig.hardware.nvidia-jetpack.configureCuda && !base.pkgs.config.cudaSupport;
assert cudaScope.cudaMajorMinorPatchVersion == "11.4.315";
assert cudaScope.backendStdenv.hostRedistSystem == "linux-aarch64";
assert cudaScope.backendStdenv.cudaCapabilities == [ "5.3" ] && !cudaScope.backendStdenv.cudaForwardCompat;
assert cudaScope.flags.cmakeCudaArchitecturesString == "53";
assert lib.versions.major cudaScope.backendStdenv.cc.version == "11";
assert cudaScope.cuda_compat == null;
# The framework fallback is isolated from the board-wide CUDA scope.
assert lib.versions.major nativePkgs.nvidia-jetpack.frameworks.opencvRaw.stdenv.cc.version == "10";
assert lib.versions.major nativePkgs.nvidia-jetpack.frameworks.legacy.stdenv.cc.version == "10";
assert lib.hasSuffix ".drv" self.packages.aarch64-linux.nano-opencv-cuda-check.drvPath;
assert lib.hasSuffix ".drv" self.packages.aarch64-linux.nano-onnxruntime-cuda-check.drvPath;
assert !baseConfig.hardware.nvidia-jetpack.nano.wayland.enable;
assert !baseConfig.hardware.nvidia-jetpack.nano.acceptance.enable;
assert !(image.config.system.build ? nanoSDCardImage);
assert safe completeImage.config;
assert lib.hasSuffix ".drv" completeImage.config.system.build.nanoSDCardImage.drvPath;
assert lib.hasSuffix ".drv" self.packages.aarch64-linux.nano-acceptance.drvPath;
assert lib.any (p: p.drvPath == nativePkgs.nvidia-jetpack.acceptance.drvPath) completeImage.config.environment.systemPackages;
assert bad [ self.nixosModules.nanoSDImage { hardware.nvidia-jetpack.nano.sdCard.bootTemplate = dummyTemplate; } ];
assert bad [ self.nixosModules.nanoSDImage {
  hardware.nvidia-jetpack.nano = {
    rootPartUUID = lib.mkForce "409da956-d31e-4ef8-bc96-64d6d61c991a";
    sdCard = { bootTemplate = dummyTemplate; diskBytes = 12345; };
  };
} ];
assert safe wayland.config && lib.elem "tegra-udrm" wayland.config.boot.kernelModules;
assert !(lib.elem "tegra-udrm" baseConfig.boot.kernelModules);
assert lib.any (o: o.name == "nano-tegra-udrm") wayland.config.hardware.deviceTree.overlays;
assert !(wayland.config.systemd.services ? nano-wayland-local);
assert lib.hasSuffix ".drv" wayland.config.system.build.toplevel.drvPath;
assert lib.hasSuffix ".drv" self.packages.aarch64-linux.nano-framework-python-env.drvPath;
assert cudaScope.cuda_nvcc.drvPath == nativePkgs.cudaPackages_11_4.cuda_nvcc.drvPath;
assert cudaScope.cuda_nvcc.drvPath == nativePkgs.nvidia-jetpack.cudaPackages.cuda_nvcc.drvPath;
assert cudaScope.saxpy.drvPath == self.packages.aarch64-linux.nano-cuda-saxpy.drvPath;
assert lib.hasSuffix ".drv" self.packages.aarch64-linux.nano-cuda-scope-check.drvPath;
assert cudaScope.saxpy.drvPath == base.pkgs.cudaPackages.saxpy.drvPath;
assert lib.hasSuffix ".drv" cudaScope.cudatoolkit.drvPath;
assert safe cudaEnabled.config && safe cudaShared.config;
assert cudaEnabled.pkgs.config.cudaSupport && cudaShared.pkgs.config.cudaSupport;
assert cudaEnabled.pkgs.cudaPackages.saxpy.drvPath == cudaScope.saxpy.drvPath;
assert lib.hasSuffix ".drv" cudaEnabled.config.system.build.toplevel.drvPath;
assert lib.hasSuffix ".drv" cudaShared.config.system.build.toplevel.drvPath;
assert safe baseConfig && safe desktop.config && safe shared.config;
assert base.pkgs.nvidia-jetpack.socType == "t210";
assert base.pkgs.nvidia-jetpack.l4tMajorMinorPatchVersion == "35.6.5";
assert baseConfig.boot.kernelPackages.kernel.modDirVersion == "5.10.216-tegra";
assert baseConfig.hardware.graphics.package.drvPath == nativePkgs.nvidia-jetpack.cuda11.driver.drvPath;
assert builtins.elem "root=PARTUUID=10000000-0000-0000-0000-000000000001" baseConfig.boot.kernelParams;
assert !baseConfig.services.xserver.enable;
assert desktop.config.services.xserver.displayManager.lightdm.enable;
assert desktop.config.systemd.defaultUnit == "multi-user.target";
assert desktop.config.systemd.services.display-manager.wantedBy == [ ];
assert !desktop.config.services.displayManager.autoLogin.enable;
assert !(baseConfig.systemd.services ? nano-usb-gadget);
assert usb.config.systemd.services ? nano-usb-gadget;
assert usb.config.services.dnsmasq.settings.interface == [ "usb0" ];
assert tpg.config.hardware.deviceTree.dtbSource != baseConfig.hardware.deviceTree.dtbSource;
assert image.config.system.build.nanoRootfs.drvPath == image.config.sdImage.rootFilesystemImage.drvPath;
assert lib.hasSuffix ".drv" baseConfig.system.build.toplevel.drvPath;
assert lib.hasSuffix ".drv" shared.config.system.build.toplevel.drvPath;
assert lib.hasSuffix ".drv" desktop.config.system.build.toplevel.drvPath;
assert lib.hasSuffix ".drv" tpg.config.system.build.toplevel.drvPath;
# The default source path must be a real derivation dependency, not evaluation
# of a source tree or a require-a-manual-bundle assertion. Cross kernel and
# TPG share one build; native source evaluation is also supported.
assert source.config.boot.kernelPackages.kernel.src.drvPath == self.packages.x86_64-linux.nano-kernel.drvPath;
assert source.config.boot.kernelPackages.kernel.pname == "linux-tegra210-b01-source";
assert sourceNative.config.boot.kernelPackages.kernel.src.drvPath == self.packages.aarch64-linux.nano-kernel.drvPath;
assert self.packages.x86_64-linux.nano-tpg-module.drvPath == self.packages.x86_64-linux.nano-kernel.drvPath;
assert self.packages.aarch64-linux.nano-tpg-module.drvPath == self.packages.aarch64-linux.nano-kernel.drvPath;
assert sourceKernel.moduleAbi.drvPath == self.packages.x86_64-linux.nano-kernel.drvPath;
assert !(baseConfig.boot.kernelPackages.kernel ? moduleAbi);
assert sourceKernel.dev.system == "aarch64-linux";
assert sourceKernel.dev.drvPath != sourceKernel.drvPath;
assert sourceKernel.stdenv.cc.version == "13.4.0";
assert !(builtins.elem "dev" sourceKernel.outputs);
assert self.packages.x86_64-linux.nano-kernel-abi.drvPath == self.packages.x86_64-linux.nano-kernel.drvPath;
assert self.packages.aarch64-linux.nano-kernel-abi.drvPath == self.packages.aarch64-linux.nano-kernel.drvPath;
assert self.packages.x86_64-linux.nano-kernel-dev.system == "x86_64-linux";
assert self.packages.aarch64-linux.nano-kernel-dev.system == "aarch64-linux";
assert lib.hasSuffix ".drv" (builtins.head sourceSdkTest.config.boot.extraModulePackages).drvPath;
assert lib.hasSuffix ".drv" sourceSdkTest.config.system.build.toplevel.drvPath;
assert safe source.config && safe sourceTpg.config;
assert source.config.hardware.deviceTree.dtbSource != sourceTpg.config.hardware.deviceTree.dtbSource;
assert lib.hasSuffix ".drv" source.config.system.build.toplevel.drvPath;
assert lib.hasSuffix ".drv" sourceNative.config.system.build.toplevel.drvPath;
assert lib.hasSuffix ".drv" sourceTpg.config.system.build.toplevel.drvPath;
assert bad [{ hardware.nvidia-jetpack.majorVersion = "6"; }];
assert bad [{ hardware.nvidia-jetpack.carrierBoard = "generic"; }];
assert bad [{ hardware.nvidia-jetpack.firmware.autoUpdate = true; }];
assert bad [{
  hardware.nvidia-jetpack.configureCuda = true;
  nixpkgs.config.cudaCapabilities = [ "8.7" ];
}];
assert bad [{
  hardware.nvidia-jetpack.configureCuda = true;
  nixpkgs.config.cudaForwardCompat = true;
}];
assert bad [{
  hardware.nvidia-jetpack.configureCuda = true;
  nixpkgs.config.cudaSupport = false;
}];
assert bad [{ hardware.nvidia-jetpack.nano.sensorlessCamera.enable = true; }];
assert bad [ sourceSelector { hardware.nvidia-jetpack.nano.sensorlessCamera = { enable = true; tpgBundle = kernelBundle; }; } ];
pkgs.runCommand "nano-module-evaluation" { } ''
  echo "Tegra210 source/override, Kbuild SDK, external module, Nano CUDA scope, and unsupported-mode assertions passed" > "$out"
''
