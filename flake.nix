{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";

    # Used only by the Tegra210 CUDA 11.4 compiler wrappers.
    nanoCuda11Compiler.url = "github:NixOS/nixpkgs/50ab793786d9de88ee30ec4e4c24fb4236fc2674";

    cuda-legacy = {
      url = "github:nixos-cuda/cuda-legacy";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, cuda-legacy, nanoCuda11Compiler, ... }:
    let
      inherit (nixpkgs) lib;

      # Keep the board-tested legacy userspace independent of the existing
      # CUDA overlay and JP5/6/7 scopes.
      nanoPkgs = import nixpkgs {
        system = "aarch64-linux";
        config = { allowUnfree = true; cudaSupport = false; cudaCapabilities = [ "5.3" ]; cudaForwardCompat = false; };
        overlays = [ self.overlays.nano ];
      };
      nanoJetpack = nanoPkgs.nvidia-jetpack;
      nanoKernelBundleFor = system: import ./pkgs/tegra210/kernel-bundle.nix {
        pkgs = import nixpkgs { inherit system; };
      };
      nanoKernelDevFor = system: kernelBundle: import ./experimental/jetson-nano/port/kernel-dev.nix {
        pkgs = import nixpkgs { inherit system; };
        inherit kernelBundle;
      };

      allSystems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs allSystems (system: f {
        pkgs = nixpkgs.legacyPackages.${system};
        inherit system;
      });

      installer_minimal_config = {
        imports = [
          "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix"
          self.nixosModules.default
        ];
        # Avoids a bunch of extra modules we don't have in the tegra_defconfig, like "ata_piix",
        hardware.enableAllHardware = lib.mkForce false;
        # Suppress nix eval warning in 26.05
        boot.zfs.forceImportRoot = false;

        hardware.nvidia-jetpack.enable = true;
      };
      aarch64_config = {
        nixpkgs = {
          buildPlatform.system = "aarch64-linux";
          hostPlatform.system = "aarch64-linux";
        };
      };
      aarch64_cross_config = {
        nixpkgs = {
          buildPlatform.system = "x86_64-linux";
          hostPlatform.system = "aarch64-linux";
        };
      };
      jetpack5_config = {
        hardware.nvidia-jetpack.majorVersion = "5";
      };
      jetpack7_config = {
        hardware.nvidia-jetpack.majorVersion = "7";
      };

      supportedConfigurations = lib.filterAttrs
        # Orin JP7 only supports >=26.05
        (_: { som, majorVersion ? "", ... }: (lib.hasPrefix "orin" som && majorVersion == "7") -> lib.versionAtLeast lib.trivial.release "26.05")
        (lib.listToAttrs (map
          (c: {
            name = c.som + lib.optionalString (c.super or false) "-super" + "-${c.carrierBoard}" + lib.optionalString (c ? majorVersion) "-jp${c.majorVersion}";
            value = c;
          }) [
          { som = "orin-agx"; carrierBoard = "devkit"; }
          { som = "orin-agx"; carrierBoard = "devkit"; majorVersion = "5"; }
          { som = "orin-agx"; carrierBoard = "devkit"; majorVersion = "7"; }
          { som = "orin-agx"; carrierBoard = "devkit"; super = true; majorVersion = "7"; }
          { som = "orin-agx-industrial"; carrierBoard = "devkit"; majorVersion = "5"; }
          { som = "orin-agx-industrial"; carrierBoard = "devkit"; }
          { som = "orin-agx-industrial"; carrierBoard = "devkit"; majorVersion = "7"; }
          { som = "orin-nx"; carrierBoard = "devkit"; }
          { som = "orin-nx"; carrierBoard = "devkit"; majorVersion = "5"; }
          { som = "orin-nx"; carrierBoard = "devkit"; majorVersion = "7"; }
          { som = "orin-nx"; carrierBoard = "devkit"; super = true; }
          { som = "orin-nx"; carrierBoard = "devkit"; super = true; majorVersion = "5"; }
          { som = "orin-nx"; carrierBoard = "devkit"; super = true; majorVersion = "7"; }
          { som = "orin-nx"; carrierBoard = "xavierNxDevkit"; }
          { som = "orin-nx"; carrierBoard = "xavierNxDevkit"; majorVersion = "5"; }
          { som = "orin-nano"; carrierBoard = "devkit"; }
          { som = "orin-nano"; carrierBoard = "devkit"; majorVersion = "5"; }
          { som = "orin-nano"; carrierBoard = "devkit"; majorVersion = "7"; }
          { som = "orin-nano"; carrierBoard = "devkit"; super = true; }
          { som = "orin-nano"; carrierBoard = "devkit"; super = true; majorVersion = "5"; }
          { som = "orin-nano"; carrierBoard = "devkit"; super = true; majorVersion = "7"; }
          { som = "thor-agx"; carrierBoard = "devkit"; }
          { som = "thor-agx-t4000"; carrierBoard = "devkit"; }
          { som = "xavier-agx"; carrierBoard = "devkit"; }
          { som = "xavier-agx-industrial"; carrierBoard = "devkit"; } # TODO: Entirely untested
          { som = "xavier-nx"; carrierBoard = "devkit"; }
          { som = "xavier-nx-emmc"; carrierBoard = "devkit"; }
        ]));

      sampleSystemModule = { lib, ... }: {
        hardware.graphics.enable = true;
        # Prevents a warning from being emitted, providing a nicer UX for
        # users, plus we don't care to actually have this fixed here.
        system.stateVersion = lib.trivial.release;
        # Just set these options to make the toplevel system evaluate without assertion errors
        fileSystems."/".fsType = "tmpfs";
        boot.loader.grub.enable = false;
        boot.loader.systemd-boot.enable = false;
        boot.zfs.forceImportRoot = false;
      };

      commonModules = [
        self.nixosModules.default
        { nixpkgs.config.allowUnfree = true; }
        sampleSystemModule
      ];

      # One package set for Orin on JetPack 6, passed to the module through
      # `readOnlyPkgs`. See "Sharing a package set between configurations" in README.md.
      orinJp6Pkgs =
        let
          args = self.lib.nixpkgsArgsFor { majorVersion = "6"; socType = "t234"; };
        in
        import nixpkgs {
          system = "aarch64-linux";
          inherit (args) overlays;
          config = args.config // { cudaSupport = true; allowUnfree = true; };
        };

      supportedNixOSConfigurations = lib.mapAttrs
        (name: cfg: (nixpkgs.lib.nixosSystem {
          modules = commonModules ++ [
            aarch64_config
            {
              hardware.nvidia-jetpack = { enable = true; } // cfg;
            }
          ];
        }))
        supportedConfigurations;

      supportedNixOSCrossConfigurations = lib.mapAttrs
        (name: cfg: (nixpkgs.lib.nixosSystem {
          modules = commonModules ++ [
            aarch64_cross_config
            {
              hardware.nvidia-jetpack = {
                enable = true;
                # Cross-compilation isn't currently supported for cuda packages upstream, and causes an huge evaluation slowdown.
                configureCuda = false;
              } // cfg;
            }
          ];
        }))
        supportedConfigurations;
    in
    {
      nixosConfigurations = {
        installer_minimal = nixpkgs.lib.nixosSystem {
          modules = [ aarch64_config installer_minimal_config ];
        };
        installer_minimal_cross = nixpkgs.lib.nixosSystem {
          modules = [ aarch64_cross_config installer_minimal_config ];
        };
        installer_minimal_jp5 = nixpkgs.lib.nixosSystem {
          modules = [ aarch64_config installer_minimal_config jetpack5_config ];
        };
        installer_minimal_cross_jp5 = nixpkgs.lib.nixosSystem {
          modules = [ aarch64_cross_config installer_minimal_config jetpack5_config ];
        };
        installer_minimal_jp7 = nixpkgs.lib.nixosSystem {
          modules = [ aarch64_config installer_minimal_config jetpack7_config ];
        };
        installer_minimal_cross_jp7 = nixpkgs.lib.nixosSystem {
          modules = [ aarch64_cross_config installer_minimal_config jetpack7_config ];
        };
      }
      // supportedNixOSConfigurations
      // {
        orin-agx-devkit-ro-nixpkgs = nixpkgs.lib.nixosSystem {
          modules = [
            nixpkgs.nixosModules.readOnlyPkgs
            { nixpkgs.pkgs = orinJp6Pkgs; }
            self.nixosModules.default
            sampleSystemModule
            {
              hardware.nvidia-jetpack = { enable = true; som = "orin-agx"; carrierBoard = "devkit"; };
            }
          ];
        };
      };

      nixosModules.default = import ./modules/default.nix {
        overlay = self.overlays.default;
        nanoOverlay = self.overlays.nano;
      };
      nixosModules.nanoSDImage = import ./modules/nano-sd-image.nix;
      templates.nano-b01 = {
        path = ./templates/nano-b01;
        description = "Private source-built original Jetson Nano B01 legacy SD image";
      };

      lib = {
        # `{ overlays, config }` for instantiating the Nixpkgs that a JetPack
        # configuration uses, from the JetPack major version and SoC. Userspace
        # only depends on these, so one package set can be shared by every
        # configuration with the same ones. See "Sharing a package set between
        # configurations" in README.md.
        nixpkgsArgsFor = import ./nixpkgs-args.nix {
          inherit lib;
          overlay = self.overlays.default;
          nanoOverlay = self.overlays.nano;
        };

        # The Jetson SoCs, and the SoC (e.g. "t234") of a
        # `hardware.nvidia-jetpack.som`, to choose a package set by SoM.
        inherit (import ./soc.nix { inherit lib; }) socs socTypeForSom;
      };

      # Deliberately not part of overlays.default: it selects a distinct
      # validated userspace for the original Nano only.
      overlays.nano = lib.composeExtensions (final: prev: {
        nvidia-jetpack-nano = import ./pkgs/tegra210 {
          pkgs = final;
          kernelBundleFor = nanoKernelBundleFor;
          cudaHostCC = (import nanoCuda11Compiler { system = final.stdenv.hostPlatform.system; }).gcc11;
          cudaHostCC10 = (import nanoCuda11Compiler { system = final.stdenv.hostPlatform.system; }).gcc10;
          pybind11Src = (import nanoCuda11Compiler { system = final.stdenv.hostPlatform.system; }).python312Packages.pybind11.src;
        };
        nvidia-jetpack = final.nvidia-jetpack-nano;
      }) (import ./pkgs/tegra210/cuda-overlay.nix);

      overlays.default = final: prev:
        # We've already applied our overlay and should not apply it again.
        # TODO(@connorbaker): Create a general "named overlay" mechanism which provides visibility into which overlays
        # were applied and the order in which they were applied.
        if prev."jetpack-nixos-overlay-applied-${self.narHash}" or false then
          { }
        else
          nixpkgs.lib.composeManyExtensions [
            # We apply cuda-legacy here ourselves instead of making users do this becauase
            # it is unlikely that users directly care about cuda-legacy as it's something
            # jetpack-nixos has traditionally supplied.
            # We apply cuda-legacy first because Connor says so.
            cuda-legacy.overlays.default
            (import ./overlay.nix)
            (_: _: { "jetpack-nixos-overlay-applied-${self.narHash}" = true; })
          ]
            final
            prev;

      packages = {
        x86_64-linux =
          let
            flashScripts = lib.mapAttrs' (n: c: lib.nameValuePair "flash-${n}" c.config.system.build.flashScript) supportedNixOSCrossConfigurations;
          in
          {
            nano-kernel = nanoKernelBundleFor "x86_64-linux";
            nano-kernel-abi = (nanoKernelBundleFor "x86_64-linux").abi;
            nano-kernel-dev = nanoKernelDevFor "x86_64-linux" (nanoKernelBundleFor "x86_64-linux");
            nano-tpg-module = (nanoKernelBundleFor "x86_64-linux").tpg;
            iso_minimal = self.nixosConfigurations.installer_minimal_cross.config.system.build.isoImage;
            iso_minimal_jp5 = self.nixosConfigurations.installer_minimal_cross_jp5.config.system.build.isoImage;
            iso_minimal_jp7 = self.nixosConfigurations.installer_minimal_cross_jp7.config.system.build.isoImage;

            inherit (self.legacyPackages.x86_64-linux)
              board-automation python-jetson;
            inherit (self.legacyPackages.x86_64-linux.cudaPackages)
              nsight_systems_host nsight_compute_host;
          }
          # Flashing and board automation scripts _only_ work on x86_64-linux
          // flashScripts;

        aarch64-linux = {
          nano-kernel = nanoKernelBundleFor "aarch64-linux";
          nano-kernel-abi = (nanoKernelBundleFor "aarch64-linux").abi;
          nano-kernel-dev = nanoKernelDevFor "aarch64-linux" (nanoKernelBundleFor "aarch64-linux");
          nano-tpg-module = (nanoKernelBundleFor "aarch64-linux").tpg;
          nano-cuda-saxpy = nanoPkgs.cudaPackages.saxpy;
          nano-cuda-scope-check = nanoPkgs.callPackage ./pkgs/tegra210/cuda-scope-check { };
          nano-pycuda-check = nanoPkgs.callPackage ./pkgs/tegra210/pycuda-check.nix { };
          nano-opencv-cuda-numeric = nanoJetpack.frameworks.opencv;
          nano-opencv-cuda-check = nanoJetpack.frameworks.opencvTest;
          nano-onnxruntime-cuda-legacy = nanoJetpack.frameworks.legacy;
          nano-onnxruntime-cuda-check = nanoJetpack.frameworks.onnxTest;
          nano-opencv-python = nanoJetpack.frameworkBindings.opencvPython;
          nano-onnxruntime-python = nanoJetpack.frameworkBindings.onnxPython;
          nano-framework-python-env = nanoJetpack.frameworkBindings.env;
          nano-framework-python-check = nanoJetpack.frameworkBindings.combinedCheck;
          nano-numpy-compat-check = nanoJetpack.frameworkBindings.numpyCheck;
          nano-opencv-python-check = nanoJetpack.frameworkBindings.opencvCheck;
          nano-onnxruntime-python-check = nanoJetpack.frameworkBindings.onnxCheck;
          nano-wayland-platforms = nanoJetpack.wayland.platforms;
          nano-wayland-compositor = nanoJetpack.wayland.weston;
          nano-wayland-tools = nanoJetpack.wayland.tools;
          nano-acceptance = nanoJetpack.acceptance;
          nano-cuda-scoped-toolkit = nanoPkgs.cudaPackages.cudatoolkit;
          nano-cuda11-driver = nanoJetpack.cuda11.driver;
          nano-cuda11-toolkit = nanoJetpack.cuda11.toolkit;
          nano-cuda11-check = nanoJetpack.cuda11.smokeTest;
          nano-cuda11-compile-check = nanoJetpack.cuda11.compilerTest;
          nano-cublas = nanoJetpack.inference.cublas;
          nano-cudnn = nanoJetpack.inference.cudnn;
          nano-tensorrt = nanoJetpack.inference.tensorrt;
          nano-inference-check = nanoJetpack.inference.libsCheck;
          nano-inference-dev-check = nanoJetpack.inference.devCheck;
          nano-tensorrt-check = nanoJetpack.inference.trtCheck;
          nano-graphics-driver = nanoJetpack.graphics.driver;
          nano-egl-check = nanoJetpack.graphics.eglCheck;
          nano-vulkan-check = nanoJetpack.graphics.vulkanCheck;
          nano-vulkan-render-check = nanoJetpack.graphics.renderCheck;
          nano-video-libraries = nanoJetpack.video.media;
          nano-video-r35 = nanoJetpack.video.launcher;
          nano-video-check = nanoJetpack.video.check;
          nano-camera-runtime = nanoJetpack.camera.runtime;
          nano-camera-r35 = nanoJetpack.camera.launcher;
          nano-camera-check = nanoJetpack.camera.check;
          nano-display-server = nanoJetpack.display.server;
          nano-display-tools = nanoJetpack.display.tools;
          nano-display-check = nanoJetpack.display.check;
          nano-desktop-input = nanoJetpack.desktop.inputDriver;
          nano-desktop-server = nanoJetpack.desktop.launcher;
          nano-desktop-check = nanoJetpack.desktop.check;
          nano-power-status = nanoJetpack.desktop.powerStatus;
          iso_minimal = self.nixosConfigurations.installer_minimal.config.system.build.isoImage;
          iso_minimal_jp5 = self.nixosConfigurations.installer_minimal_jp5.config.system.build.isoImage;
          iso_minimal_jp7 = self.nixosConfigurations.installer_minimal_jp7.config.system.build.isoImage;
        };
      };

      checks = forAllSystems ({ pkgs, system, ... }: {
        formatting = pkgs.stdenv.mkDerivation {
          name = "repo-formatting";
          src = self;
          buildPhase = ''
            ${lib.getExe self.formatter.${system}} --fail-on-change --no-cache && touch $out
          '';
        };
        dlopenOverride = pkgs.runCommand "dlopen-override-test" { } ''
          ${lib.getExe self.legacyPackages.${system}.tests.dlopen-override} && touch $out
        '';
        otaUtils = self.legacyPackages.${system}.nvidia-jetpack5.tests.ota-utils;
        nanoModule = import ./tests/nano-module.nix { inherit self nixpkgs pkgs; };
        nanoImageAssembly = import ./tests/nano-image-assembly.nix { inherit pkgs; };
      });

      formatter = forAllSystems ({ pkgs, ... }: import ./treefmt.nix pkgs);

      legacyPackages = forAllSystems ({ system, ... }:
        let
          pkgs =
            (import nixpkgs {
              inherit system;
              config = {
                allowUnfree = true;
                cudaCapabilities = if system == "aarch64-linux" then [ "7.2" "8.7" ] else [ ];
                cudaSupport = true;
              };
              overlays = [ self.overlays.default ];
            });
        in
        pkgs.nvidia-jetpack // {
          # For JetPack 5, both Xavier and Orin are supported.
          inherit (pkgs) nvidia-jetpack5;
          # For JetPack 6, only Orin is supported.
          inherit (pkgs.pkgsForCudaArch.sm_87) nvidia-jetpack6;
          # For JetPack 7[^1], only Thor is supported.[^2]
          # [^1] As of this writing
          # [^2] Thor being sm_110, not sm_101, as it is referred to in CUDA 12.7[^3]-12.9.
          # [^3] CUDA 12.7 was never released but is regularly referred to in NVIDIA's documentation.
          inherit (pkgs.pkgsForCudaArch.sm_110) nvidia-jetpack7;
        } // lib.optionalAttrs (system == "aarch64-linux") {
          nvidia-jetpack-nano = nanoJetpack;
        }
      );
    };
}
