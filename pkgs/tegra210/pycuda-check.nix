{ writeShellApplication, cudaPackages, python3 }:
writeShellApplication {
  name = "nano-pycuda-check";
  runtimeInputs = [
    cudaPackages.cudatoolkit
    (python3.withPackages (ps: [ ps.pycuda ]))
  ];
  text = ''
    unset LD_LIBRARY_PATH CUDA_HOME CUDA_PATH
    export CUDA_CACHE_DISABLE=1
    exec python3 -I ${./pycuda-check.py}
  '';
}
