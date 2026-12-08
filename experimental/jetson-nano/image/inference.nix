{ pkgs, lib, cuda11 }:
let
  sources = builtins.fromJSON (builtins.readFile ./inference-sources.json);
  cudaSources = builtins.fromJSON (builtins.readFile ./cuda11-sources.json);
  fetch = entry: pkgs.fetchurl { inherit (entry) url sha256; };
  deb = name: fetch sources.${name};
  # All vendor files remain input-hash-pinned and no Debian scripts are run.
  # Retain shared libraries and development headers, not large static archives.
  package = { pname, version, packages, dependencies ? [], extra ? "" }:
    pkgs.stdenvNoCC.mkDerivation {
      inherit pname version;
      dontUnpack = true;
      dontStrip = true;
      nativeBuildInputs = [ pkgs.dpkg pkgs.autoPatchelfHook ];
      buildInputs = [ pkgs.stdenv.cc.cc.lib pkgs.zlib cuda11.driver cuda11.toolkit ] ++ dependencies;
      appendRunpaths = [ "$ORIGIN" "${cuda11.driver}/lib" "${cuda11.toolkit}/lib" ]
        ++ map (p: "${p}/lib") dependencies;
      installPhase = ''
        runHook preInstall
        mkdir -p "$out/lib" "$out/include" "$out/bin" "$out/share/licenses"
        ${lib.concatMapStringsSep "\n" (name: ''
          mkdir tree
          dpkg-deb -x ${deb name} tree
          for dir in tree/usr/lib/aarch64-linux-gnu tree/usr/local/cuda-11.4/targets/aarch64-linux/lib; do
            if [ -d "$dir" ]; then
              find "$dir" -maxdepth 1 \( -type f -o -type l \) -name 'lib*.so*' -exec cp -a -t "$out/lib" {} +
            fi
          done
          for dir in tree/usr/include/aarch64-linux-gnu tree/usr/local/cuda-11.4/targets/aarch64-linux/include; do
            if [ -d "$dir" ]; then cp -a "$dir/." "$out/include/"; fi
          done
          if [ -f tree/usr/src/tensorrt/bin/trtexec ]; then
            cp -a tree/usr/src/tensorrt/bin/trtexec "$out/bin/"
          fi
          if [ -d tree/usr/share/doc/${name} ]; then
            cp -a tree/usr/share/doc/${name} "$out/share/licenses/${name}"
          fi
          rm -rf tree
        '') packages}
        ${extra}
        # Reject dangling links, e.g. distro alternatives not extracted from debs.
        if find "$out" -xtype l | grep -q .; then
          find "$out" -xtype l
          echo 'Dangling library or header links' >&2
          exit 1
        fi
        runHook postInstall
      '';
      meta = { license = lib.licenses.unfree; platforms = [ "aarch64-linux" ]; };
    };
  cublas = package {
    pname = "nano-cublas"; version = "11.6.6.84";
    packages = [ "libcublas-11-4" "libcublas-dev-11-4" ];
  };
  cudnn = package {
    pname = "nano-cudnn"; version = "8.6.0.166";
    packages = [ "libcudnn8" "libcudnn8-dev" ];
    dependencies = [ cublas ];
    extra = ''
      # Debian's alternatives system normally makes these non-versioned links.
      for file in "$out/include/"*_v8.h; do ln -sfn "$(basename "$file")" "''${file%_v8.h}.h"; done
    '';
  };
  tensorrt = package {
    pname = "nano-tensorrt"; version = "8.5.2";
    packages = [ "libcudla-11-4" "libnvinfer8" "libnvinfer-plugin8" "libnvonnxparsers8"
      "libnvparsers8" "libnvinfer-bin" "libnvinfer-dev" "libnvinfer-plugin-dev"
      "libnvonnxparsers-dev" "libnvparsers-dev" ];
    dependencies = [ cublas cudnn ];
    # TensorRT has a link-time dependency on cuDLA, even when using only CUDA.
    # Include official matching R35 ABI dependencies, but do not enable DLA:
    # the original Nano has no DLA accelerator.
    extra = ''
      dpkg-deb -x ${fetch cudaSources.nvidia-l4t-core} core
      cp -a core/usr/lib/aarch64-linux-gnu/tegra/libnvdla_{runtime,compiler}.so "$out/lib/"
      cp core/usr/share/doc/nvidia-l4t-core/copyright "$out/share/licenses/nvidia-l4t-core-copyright"
    '';
  };
  libsCheck = pkgs.writeShellApplication {
    name = "nano-cuda11-libs-check";
    runtimeInputs = [ pkgs.python3 ];
    text = ''
      export CUDA_CACHE_DISABLE=1
      export LD_LIBRARY_PATH=${cuda11.driver}/lib:${cuda11.toolkit}/lib:${cublas}/lib:${cudnn}/lib
      exec python3 -I ${./cuda-tests}/cuda_libs_probe.py --runtime ${cuda11.toolkit}/lib/libcudart.so.11.0 \
        --cublas ${cublas}/lib/libcublas.so.11 --cudnn ${cudnn}/lib/libcudnn.so.8 \
        --lib-root ${cuda11.driver} --lib-root ${cuda11.toolkit} --lib-root ${cublas} --lib-root ${cudnn}
    '';
  };
  trtCheck = pkgs.writeShellApplication {
    name = "nano-tensorrt-check";
    runtimeInputs = [ pkgs.python3 pkgs.coreutils tensorrt ];
    text = ''
      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      unset LD_LIBRARY_PATH
      export CUDA_CACHE_PATH="$work/cache"
      model=${./inference-tests}
      python3 -I "$model/trt_check.py" input "$work/input.bin"
      for precision in fp32 fp16; do
        flags=()
        if [ "$precision" = fp16 ]; then flags+=(--fp16); tolerance=0.05; else tolerance=0.001; fi
        echo "===== TensorRT $precision: ONNX build and inference ====="
        timeout -k 10 300 trtexec --onnx="$model/tiny_cnn.onnx" --memPoolSize=workspace:256 \
          --duration=2 --warmUp=200 --loadInputs=input:"$work/input.bin" \
          --saveEngine="$work/$precision.engine" --exportOutput="$work/$precision.json" "''${flags[@]}"
        python3 -I "$model/trt_check.py" check "$work/$precision.json" "$model/expected.json" "$tolerance"
        echo "===== TensorRT $precision: reload serialized engine ====="
        timeout -k 10 120 trtexec --loadEngine="$work/$precision.engine" --duration=1 --warmUp=100 \
          --loadInputs=input:"$work/input.bin" --exportOutput="$work/$precision-reload.json"
        python3 -I "$model/trt_check.py" check "$work/$precision-reload.json" "$model/expected.json" "$tolerance"
      done
      echo TENSORRT_CHECK=PASS
    '';
  };
  devCheck = pkgs.writeShellApplication {
    name = "nano-inference-dev-check";
    runtimeInputs = [ cuda11.toolkit pkgs.coreutils ];
    text = ''
      work=$(mktemp -d)
      trap 'rm -rf "$work"' EXIT
      unset LD_LIBRARY_PATH
      export CUDA_CACHE_DISABLE=1
      nvcc --cudart shared -std=c++14 -arch=sm_53 -O2 \
        -I${cublas}/include -I${cudnn}/include -I${tensorrt}/include \
        -L${cublas}/lib -L${cudnn}/lib -L${tensorrt}/lib \
        -lcublas -lcudnn -lnvinfer -lnvonnxparser \
        -Xlinker -rpath -Xlinker ${cublas}/lib:${cudnn}/lib:${tensorrt}/lib \
        ${./inference-tests/development_check.cu} -o "$work/development_check"
      "$work/development_check"
    '';
  };
in { inherit cublas cudnn tensorrt libsCheck trtCheck devCheck; }
