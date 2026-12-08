{ pkgs, lib, cudaHostCC }:
let
  sources = builtins.fromJSON (builtins.readFile ./cuda11-sources.json);
  deb = name: let entry = sources.${name}; in pkgs.fetchurl {
    inherit (entry) url sha256;
  };
  nativeLibs = [ pkgs.stdenv.cc.cc.lib ];
  # GCC 11 from the pinned historical Nixpkgs is a build-only tool. Rewrap
  # its compiler with the current NixOS libc/binutils for generated programs.
  hostCompiler = pkgs.wrapCCWith { cc = cudaHostCC.cc; };
  driver = pkgs.stdenvNoCC.mkDerivation {
    pname = "nano-cuda11-driver";
    version = "35.6.5";
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [ pkgs.dpkg pkgs.autoPatchelfHook ];
    buildInputs = nativeLibs;
    appendRunpaths = [ "$ORIGIN" ];
    installPhase = ''
      runHook preInstall
      dpkg-deb -x ${deb "nvidia-l4t-core"} core
      dpkg-deb -x ${deb "nvidia-l4t-cuda"} cuda
      dpkg-deb -x ${deb "nvidia-l4t-3d-core"} jit
      mkdir -p "$out/lib" "$out/share/licenses/nano-cuda11"
      corelib=core/usr/lib/aarch64-linux-gnu/tegra
      cudalib=cuda/usr/lib/aarch64-linux-gnu/tegra
      jitlib=jit/usr/lib/aarch64-linux-gnu/tegra
      # Only the compute ABI and its transitive/dlopen dependencies: the
      # driver, resource-manager libraries and PTX JIT from reference R35.
      for name in libnvos libnvsocsys libnvsciipc libnvrm_chip libnvrm_gpu \
        libnvrm_host1x libnvrm_mem libnvrm_sync libnvrm_surface libnvcolorutil; do
        cp -a "$corelib/$name.so" "$out/lib/"
      done
      cp -a "$cudalib/"libcuda.so* "$cudalib/libnvcucompat.so" "$out/lib/"
      cp -a "$jitlib/"libnvidia-ptxjitcompiler.so* "$jitlib/"libnvidia-nvvm.so* "$out/lib/"
      ln -s libnvidia-nvvm.so.4 "$out/lib/libnvidia-nvvm.so"
      for pair in core:nvidia-l4t-core cuda:nvidia-l4t-cuda jit:nvidia-l4t-3d-core; do
        tree="''${pair%:*}"; pkg="''${pair#*:}"
        cp "$tree/usr/share/doc/$pkg/copyright" "$out/share/licenses/nano-cuda11/$pkg-copyright"
      done
      runHook postInstall
    '';
    meta = { license = lib.licenses.unfree; platforms = [ "aarch64-linux" ]; };
  };
  toolkitNames = [ "cuda-cudart-11-4" "cuda-cudart-dev-11-4" "cuda-driver-dev-11-4"
    "cuda-cccl-11-4" "cuda-nvcc-11-4" "cuda-nvrtc-11-4" "cuda-nvrtc-dev-11-4" ];
  toolkit = pkgs.stdenvNoCC.mkDerivation {
    pname = "nano-cuda-toolkit";
    version = "11.4.315";
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [ pkgs.dpkg pkgs.autoPatchelfHook pkgs.makeWrapper ];
    buildInputs = nativeLibs;
    appendRunpaths = [ "$ORIGIN" "${driver}/lib" ];
    installPhase = ''
      runHook preInstall
      mkdir -p "$out" "$out/share/licenses/nano-cuda11"
      ${lib.concatMapStringsSep "\n" (name: ''
        mkdir ${name}
        dpkg-deb -x ${deb name} ${name}
        cp -a ${name}/usr/local/cuda-11.4/. "$out/"
        if [ -d ${name}/usr/share/doc/${name} ]; then
          cp -a ${name}/usr/share/doc/${name} "$out/share/licenses/nano-cuda11/${name}"
        fi
      '') toolkitNames}
      ln -s targets/aarch64-linux/lib "$out/lib"
      runHook postInstall
    '';
    # NVIDIA ships nvcc, cicc and ptxas for aarch64. Keep their relative
    # toolkit layout, force canonical argv0 even via the system-profile symlink,
    # enable the tested GCC 11 host compiler and CUDA 11
    # compiler-version override used in the reference port.
    postFixup = ''
      wrapProgram "$out/bin/nvcc" \
        --argv0 "$out/bin/nvcc" \
        --add-flags "-ccbin ${hostCompiler}/bin/g++ -allow-unsupported-compiler" \
        --prefix PATH : "${lib.makeBinPath [ hostCompiler pkgs.binutils pkgs.coreutils ]}" \
        --prefix LD_LIBRARY_PATH : "$out/lib:${driver}/lib"
    '';
    meta = { license = lib.licenses.unfree; platforms = [ "aarch64-linux" ]; };
  };
  smokeTest = pkgs.writeShellApplication {
    name = "nano-cuda11-check";
    runtimeInputs = [ pkgs.python3 ];
    text = ''
      export CUDA_CACHE_DISABLE=1
      export LD_LIBRARY_PATH=${driver}/lib:${toolkit}/lib
      exec python3 -I ${./cuda-tests/cuda11_probe.py} \
        --driver ${driver}/lib/libcuda.so.1 --runtime ${toolkit}/lib/libcudart.so.11.0 \
        --expect-driver 11040 --lib-root ${driver} --lib-root ${toolkit} "$@"
    '';
  };
  compilerTest = pkgs.writeShellApplication {
    name = "nano-cuda11-compile-check";
    runtimeInputs = [ toolkit pkgs.coreutils ];
    text = ''
      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      export CUDA_CACHE_DISABLE=1
      export LD_LIBRARY_PATH=${driver}/lib:${toolkit}/lib
      nvcc --version
      nvcc -std=c++11 -O2 -arch=sm_53 --cudart shared ${./cuda-tests/vector_add.cu} -o "$work/vector_add"
      "$work/vector_add"
    '';
  };
in { inherit driver toolkit smokeTest compilerTest hostCompiler; }
