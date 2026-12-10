{
  description = "Original Jetson Nano B01 private NixOS SD card configuration";
  inputs.jetpack.url = "github:jcfurey/jetpack-nixos/jetson-nano-p3450-port";
  inputs.nixpkgs.follows = "jetpack/nixpkgs";
  outputs = { nixpkgs, jetpack, ... }:
    let
      common = [
        jetpack.nixosModules.default
        jetpack.nixosModules.nanoSDImage
        ./configuration.nix
      ];
      mk = extra: nixpkgs.lib.nixosSystem { modules = common ++ extra; };
    in {
      nixosConfigurations.nano-b01 = mk [ ];
      nixosConfigurations.nano-b01-full = mk [{
        hardware.nvidia-jetpack.nano = {
          acceptance.enable = true;
          wayland.enable = true;
        };
      }];
    };
}
