{
  description = "Experimental Jetson Nano B01 (Tegra210) NixOS port";

  inputs = {
    # Match the Nixpkgs revision used by the reference jetpack-nixos checkout.
    nixpkgs.url = "github:nixos/nixpkgs/714a5f8c4ead6b31148d829288440ed033ccc041";
    # Pinned to the exact revision with the board-tested kernel patch series.
    nano-reference = {
      url = "github:igsova/jetson-nano-ubuntu-26/e51e51d46539201fbbadadf9a18317914ddd0081";
      flake = false;
    };
    tegra-kernel = {
      url = "github:OE4T/linux-tegra-5.10/4bce4d148ef3ff159ab55c127d8761aeaac5cc28";
      flake = false;
    };
    tegra-r32 = {
      url = "github:OE4T/linux-tegra-4.9/6944a5ce1dae5947ff24ada6b6592d9e3062d38c";
      flake = false;
    };
  };

  outputs = inputs@{ self, nixpkgs, ... }:
    {
      packages = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (system:
        let
          pkgs = import nixpkgs { inherit system; };
          kernel = pkgs.callPackage ./kernel.nix {
            kernelSource = inputs.tegra-kernel;
            r32Source = inputs.tegra-r32;
            nanoPatches = inputs.nano-reference + "/patches/jp5";
            crossGcc = if system == "x86_64-linux" then pkgs.pkgsCross.aarch64-multiplatform.buildPackages.gcc13 else pkgs.gcc13;
          };
        in
        {
          inherit kernel;
          tpg = kernel.tpg;
          abi = kernel.abi;
          dev = import ./kernel-dev.nix { inherit pkgs; kernelBundle = kernel; };
          default = kernel;
        });
    };
}
