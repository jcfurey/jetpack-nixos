{
  description = "Experimental headless NixOS rootfs for original Jetson Nano B01";
  inputs.nixpkgs.url = "github:nixos/nixpkgs/714a5f8c4ead6b31148d829288440ed033ccc041";
  # Isolated legacy host compiler for NVIDIA CUDA 11.4, not the OS package set.
  inputs.cuda11Compiler.url = "github:NixOS/nixpkgs/50ab793786d9de88ee30ec4e4c24fb4236fc2674";
  outputs = { self, nixpkgs, cuda11Compiler }: let
    cudaHostCC = (import cuda11Compiler { system = "aarch64-linux"; }).gcc11;
    pkgs = import nixpkgs { system = "aarch64-linux"; config.allowUnfree = true; };
    cuda11 = import ./cuda11.nix { inherit pkgs cudaHostCC; inherit (pkgs) lib; };
    graphics = import ./graphics.nix { inherit pkgs cuda11; inherit (pkgs) lib; };
    video = import ./video.nix { inherit pkgs cuda11 graphics; inherit (pkgs) lib; };
    display = import ./display.nix { inherit pkgs cuda11 graphics; inherit (pkgs) lib; };
    desktop = import ./desktop.nix { inherit pkgs cuda11 graphics display; inherit (pkgs) lib; };
    camera = import ./camera.nix { inherit pkgs cuda11 graphics video; inherit (pkgs) lib; };
    inference = import ./inference.nix { inherit pkgs cuda11; inherit (pkgs) lib; };
  in {
    nixosConfigurations.nano-b01 = nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      specialArgs = { inherit cudaHostCC; };
      modules = [ ./configuration.nix ];
    };
    # Optional sensorless candidate. The normal nano-b01 output is unchanged.
    nixosConfigurations.nano-b01-tpg = nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      specialArgs = { inherit cudaHostCC; };
      modules = [ ./configuration.nix ./camera-tpg-module.nix ];
    };
    nixosConfigurations.nano-b01-desktop = nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      specialArgs = { inherit cudaHostCC; };
      modules = [ ./configuration.nix ./desktop-module.nix ];
    };
    packages.aarch64-linux = {
      rootfs = self.nixosConfigurations.nano-b01.config.sdImage.rootFilesystemImage;
      inherit (inference) cublas cudnn tensorrt;
      graphics-driver = graphics.driver;
      egl-check = graphics.eglCheck;
      vulkan-check = graphics.vulkanCheck;
      vulkan-render-check = graphics.renderCheck;
      video-r35 = video.launcher;
      video-libraries = video.media;
      video-check = video.check;
      camera-runtime = camera.runtime;
      camera-r35 = camera.launcher;
      camera-check = camera.check;
      display-server = display.server;
      display-tools = display.tools;
      display-check = display.check;
      desktop-input = desktop.inputDriver;
      desktop-server = desktop.launcher;
      desktop-check = desktop.check;
      power-status = desktop.powerStatus;
      cuda11-libs-check = inference.libsCheck;
      tensorrt-check = inference.trtCheck;
      inference-dev-check = inference.devCheck;
      cuda11-driver = cuda11.driver;
      cuda11-toolkit = cuda11.toolkit;
      cuda11-check = cuda11.smokeTest;
      cuda11-compile-check = cuda11.compilerTest;
    };
    devShells.aarch64-linux.cuda11 = pkgs.mkShell {
      packages = [ cuda11.toolkit cuda11.hostCompiler cuda11.smokeTest cuda11.compilerTest inference.cublas inference.cudnn inference.tensorrt inference.libsCheck inference.trtCheck inference.devCheck ];
      CUBLAS_ROOT = "${inference.cublas}";
      CUDNN_ROOT = "${inference.cudnn}";
      TENSORRT_ROOT = "${inference.tensorrt}";
      CUDA_HOME = "${cuda11.toolkit}";
      CUDA_PATH = "${cuda11.toolkit}";
      LD_LIBRARY_PATH = "${cuda11.driver}/lib:${cuda11.toolkit}/lib:${inference.cublas}/lib:${inference.cudnn}/lib:${inference.tensorrt}/lib";
    };
  };
}
