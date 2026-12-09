{ pkgs, lib, cudaHostCC, ... }:
let
  cuda11 = import ./cuda11.nix { inherit pkgs lib cudaHostCC; };
  graphics = import ./graphics.nix { inherit pkgs lib cuda11; };
  video = import ./video.nix { inherit pkgs lib cuda11 graphics; };
in {
  environment.systemPackages = [ video.launcher video.check pkgs.gst_all_1.gstreamer ];
  # Codec and VIC nodes only; do not expose camera/crypto/debug nodes.
  services.udev.extraRules = ''
    ACTION=="add|change", KERNEL=="nvhost-msenc|nvhost-nvdec|nvhost-ctrl-nvdec|nvhost-nvjpg|nvhost-vic", GROUP="video", MODE="0660"
  '';
}
