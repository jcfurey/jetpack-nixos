{ pkgs, lib, cudaHostCC, ... }@args:
let cuda11 = args.nanoJetpack.cuda11 or (import ./cuda11.nix { inherit pkgs lib cudaHostCC; });
    inference = args.nanoJetpack.inference or (import ./inference.nix { inherit pkgs lib cuda11; });
in {
  # NixOS's driver path allows CUDA jobs to find the actual libcuda, not
  # the CUDA toolkit's link-time stub. No graphics desktop or nouveau.
  hardware.graphics.enable = true;
  hardware.graphics.package = cuda11.driver;
  environment.systemPackages = [ cuda11.toolkit cuda11.smokeTest cuda11.compilerTest inference.cublas inference.cudnn inference.tensorrt inference.libsCheck inference.trtCheck inference.devCheck ];
  environment.sessionVariables = {
    CUBLAS_ROOT = "${inference.cublas}";
    CUDNN_ROOT = "${inference.cudnn}";
    TENSORRT_ROOT = "${inference.tensorrt}";
    CUDA_PATH = "${cuda11.toolkit}";
    CUDA_HOME = "${cuda11.toolkit}";
  };
  # The reference board uses video-group access to the GPU's compute nodes;
  # debug/profiling and privileged scheduler nodes stay restricted.
  services.udev.extraRules = ''
    ACTION=="add|change", KERNEL=="nvmap|nvhost-as-gpu|nvhost-ctrl-gpu|nvhost-gpu|nvhost-tsg-gpu|nvhost-ctrl|nvhost-power-gpu", GROUP="video", MODE="0660"
    ACTION=="add|change", KERNEL=="nvhost-nvsched-gpu", GROUP="video", MODE="0640"
    ACTION=="add|change", SUBSYSTEM=="nvidia-gpu-v2", KERNEL=="as|channel|ctrl|tsg", GROUP="video", MODE="0660"
    ACTION=="add|change", SUBSYSTEM=="nvidia-gpu-v2", KERNEL=="nvsched", GROUP="video", MODE="0640"
    ACTION=="add|change", SUBSYSTEM=="nvidia-gpu-v2-power", KERNEL=="power", GROUP="video", MODE="0660"
    ACTION=="add|change", SUBSYSTEM=="host1x", GROUP="video", MODE="0660"
    ACTION=="add|change", SUBSYSTEM=="dma_heap", KERNEL=="system|system_heap", GROUP="video", MODE="0660"
  '';
}
