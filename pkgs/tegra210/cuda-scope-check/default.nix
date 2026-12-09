{ lib, cudaPackages, cmake, autoAddDriverRunpath }:
# A normal consumer of the Nixpkgs CUDA package API, not the board-specific
# diagnostic wrappers. Runtime checks are performed on the actual Nano.
cudaPackages.backendStdenv.mkDerivation {
  pname = "nano-cuda-scope-check";
  version = "1";
  src = ./src;
  strictDeps = true;
  nativeBuildInputs = [ cmake cudaPackages.cuda_nvcc autoAddDriverRunpath ];
  buildInputs = with cudaPackages; [
    cuda_cccl cuda_cudart cuda_nvrtc libcublas libcufft libcurand libcusolver libcusparse libnpp
  ];
  cmakeFlags = [
    (lib.cmakeFeature "CMAKE_CUDA_ARCHITECTURES" cudaPackages.flags.cmakeCudaArchitecturesString)
  ];
  meta = {
    description = "Numerical GPU acceptance checks for the standard Nano CUDA package scope";
    license = lib.licenses.mit;
    mainProgram = "nano-cuda-scope-check";
    platforms = [ "aarch64-linux" ];
  };
}
