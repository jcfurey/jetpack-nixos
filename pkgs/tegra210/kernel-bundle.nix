# Use fixed-output, lazily fetched sources from the existing pinned port
# lock. Ordinary Xavier/Orin/Thor flake evaluation never fetches these
# large kernel trees, and the source pins have a single source of truth.
{ pkgs }:
let
  inherit (pkgs) lib;
  port = ../../experimental/jetson-nano/port;
  nodes = (builtins.fromJSON (builtins.readFile (port + "/flake.lock"))).nodes;
  fetch = name:
    let src = nodes.${name}.locked;
    in pkgs.fetchFromGitHub {
      inherit (src) owner repo rev;
      hash = src.narHash;
      name = "source";
    };
  system = pkgs.stdenv.hostPlatform.system;
  crossGcc =
    if system == "x86_64-linux" then pkgs.pkgsCross.aarch64-multiplatform.buildPackages.gcc13
    else pkgs.gcc13;
in
assert lib.assertMsg (builtins.elem system [ "x86_64-linux" "aarch64-linux" ]) "Nano kernel build requires x86_64-linux or aarch64-linux.";
pkgs.callPackage (port + "/kernel.nix") {
  inherit crossGcc;
  kernelSource = fetch "tegra-kernel";
  r32Source = fetch "tegra-r32";
  nanoPatches = (fetch "nano-reference") + "/patches/jp5";
}
