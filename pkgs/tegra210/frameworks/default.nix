# Experimental framework compatibility packages for the original Nano.
# Keep the current Nixpkgs framework defaults untouched. The OpenCV
# numeric subset uses its standard Nixpkgs package function; the pinned
# legacy ONNX Runtime recipe is C++ only.
{ pkgs, gcc10 }:
let
  inherit (pkgs) lib;
  # CUDA 11.4's front end misparses the GCC 11 std::function headers.
  # Use a separate scope only for consumers that need GCC 10.
  rawGcc10 = gcc10.cc;
  cc10 = pkgs.wrapCCWith {
    cc = rawGcc10 // {
      hardeningUnsupportedFlags = (rawGcc10.hardeningUnsupportedFlags or [])
        ++ [ "strictflexarrays1" "strictflexarrays3" ];
    };
  };
  cuda10 = pkgs.cudaPackages.overrideScope (_: old: {
    backendStdenv = pkgs.stdenvAdapters.useLibsFrom pkgs.stdenv
      (pkgs.overrideCC old.backendStdenv cc10);
  });
in rec {
  opencvRaw = (pkgs.opencv4.override {
    cudaPackages = cuda10;
    enableCuda = true;
    enableContrib = true;
    enableCublas = true;
    enableCufft = true;
    enableCudnn = false;
    enableLto = false;
    enableJPEG = false;
    enablePNG = false;
    enableTIFF = false;
    enableWebP = false;
    enableEXR = false;
    enableJPEG2000 = false;
    enableEigen = false;
    enableBlas = false;
    enableVA = false;
    enableFfmpeg = false;
    enableGStreamer = false;
    enablePython = false;
    runAccuracyTests = false;
    runPerformanceTests = false;
    enabledModules = [ "core" "cudev" "cudaarithm" ];
  }).overrideAttrs (old: {
    # No unused pretrained-feature downloads for a numeric-only build.
    preConfigure = ''
      cmakeFlagsArray+=("-DOPENCV_EXTRA_MODULES_PATH=$PWD/opencv_contrib")
    '';
    cmakeFlags = builtins.filter (x: !(lib.hasPrefix "-DNVIDIA_OPTICAL_FLOW_2_0_HEADERS_PATH" x)) old.cmakeFlags ++ [
      "-DWITH_OPENCL=OFF" "-DWITH_LAPACK=OFF" "-DBUILD_EXAMPLES=OFF"
      "-DWITH_KLEIDICV=OFF" "-DWITH_ADE=OFF"
    ];
    buildInputs = builtins.filter (p: p != pkgs.nvidia-optical-flow-sdk) old.buildInputs;
  });
  # OpenCV links libcudart statically. Its libopencv_core dlopens the
  # driver itself, so the application's RUNPATH is not sufficient.
  opencv = pkgs.stdenvNoCC.mkDerivation {
    pname = "nano-opencv-cuda-numeric";
    inherit (opencvRaw) version;
    outputs = [ "out" "cxxdev" ];
    dontUnpack = true;
    dontFixup = true;
    nativeBuildInputs = [ pkgs.patchelf ];
    installPhase = ''
      runHook preInstall
      mkdir -p "$out" "$cxxdev"
      cp -a ${opencvRaw}/. "$out/"
      cp -a ${opencvRaw.cxxdev}/. "$cxxdev/"
      chmod -R u+w "$out" "$cxxdev"
      # Preserve the multi-output CMake and pkg-config interface.
      while IFS= read -r -d "" file; do
        sed -i -e "s|${opencvRaw.cxxdev}|$cxxdev|g" -e "s|${opencvRaw}|$out|g" "$file"
      done < <(find "$out" "$cxxdev" -type f -print0 |
        xargs -0 -r grep -IlZ -e "${opencvRaw.cxxdev}" -e "${opencvRaw}" || true)
      while IFS= read -r -d "" link; do
        target=$(readlink "$link")
        adjusted=$(printf '%s' "$target" | sed -e "s|${opencvRaw.cxxdev}|$cxxdev|g" -e "s|${opencvRaw}|$out|g")
        if [ "$target" != "$adjusted" ]; then
          ln -sfn "$adjusted" "$link"
        fi
      done < <(find "$out" "$cxxdev" -type l -print0)
      while IFS= read -r -d "" file; do
        rpath=$(patchelf --print-rpath "$file" 2>/dev/null) || continue
        rpath=$(printf '%s' "$rpath" | sed -e "s|${opencvRaw.cxxdev}|$cxxdev|g" -e "s|${opencvRaw}|$out|g")
        case "$file" in
          "$out"/lib/libopencv_*.so.*) rpath="''${rpath:+$rpath:}/run/opengl-driver/lib" ;;
        esac
        patchelf --set-rpath "$rpath" "$file"
      done < <(find "$out" -type f -print0)
      runHook postInstall
    '';
    passthru = { cudaSupport = true; };
    meta = opencvRaw.meta // {
      description = "OpenCV CUDA numeric subset for the original Jetson Nano";
      outputsToInstall = [ "out" "cxxdev" ];
    };
  };
  legacySrc = pkgs.fetchFromGitHub {
    owner = "microsoft";
    repo = "onnxruntime";
    rev = "v1.12.1";
    sha256 = "sha256-wwllEemiHTp9aJcCd1gsTS4WUVMp5wW+4i/+6DzmAeM=";
    fetchSubmodules = true;
  };
  legacyAbseil = pkgs.fetchurl {
    url = "https://github.com/abseil/abseil-cpp/archive/refs/tags/20211102.0.zip";
    sha256 = "sha256-pFZ/8C+spnG5XjHTFbqxi0K2xvGmDpHG6oTlohQhEsI=";
  };
  legacy = cuda10.backendStdenv.mkDerivation {
    pname = "nano-onnxruntime-cuda";
    version = "1.12.1";
    src = legacySrc;
    strictDeps = true;
    enableParallelBuilding = true;
    nativeBuildInputs = [ pkgs.cmake pkgs.unzip pkgs.pkg-config pkgs.python3 cuda10.cuda_nvcc pkgs.autoAddDriverRunpath ];
    buildInputs = [ pkgs.zlib pkgs.libpng ] ++ (with cuda10; [
      cuda_cccl cuda_cudart libcublas libcufft libcurand libcusparse libcusolver cudnn
    ]);
    cmakeDir = "../cmake";
    cmakeFlags = [
      "-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
      "-DCMAKE_POLICY_DEFAULT_CMP0146=OLD"
      "-DCMAKE_POLICY_DEFAULT_CMP0169=OLD"
      "-Donnxruntime_BUILD_SHARED_LIB=ON"
      "-Donnxruntime_BUILD_UNIT_TESTS=OFF"
      "-Donnxruntime_ENABLE_PYTHON=OFF"
      "-Donnxruntime_ENABLE_LTO=OFF"
      "-Donnxruntime_USE_CUDA=ON"
      "-Donnxruntime_USE_NCCL=OFF"
      "-Donnxruntime_USE_MPI=OFF"
      "-Donnxruntime_USE_DNNL=OFF"
      "-Donnxruntime_USE_TENSORRT=OFF"
      "-Donnxruntime_ENABLE_CUDA_PROFILING=OFF"
      "-Donnxruntime_CUDA_HOME=${cuda10.cudatoolkit}"
      "-Donnxruntime_CUDNN_HOME=${cuda10.cudnn}"
      "-DCMAKE_CUDA_ARCHITECTURES=53"
      "-Donnxruntime_NVCC_THREADS=1"
    ];
    postPatch = ''
      # Populate the fixed-output dependency explicitly. The emulated
      # CMake FetchContent sub-build can hang when reaping Ninja children.
      unzip -q ${legacyAbseil} -d cmake/external
      chmod -R u+w cmake/external/abseil-cpp-20211102.0
      (cd cmake/external/abseil-cpp-20211102.0
       patch --binary --ignore-whitespace -p1 < ../../patches/abseil/Fix_Nvidia_Build_Break.patch)
      substituteInPlace cmake/libonnxruntime.pc.cmake.in \
        --replace-fail '$'{prefix}/@CMAKE_INSTALL_ @CMAKE_INSTALL_
    '';
    preConfigure = ''
      cmakeFlagsArray+=("-DFETCHCONTENT_SOURCE_DIR_ABSEIL_CPP=$PWD/cmake/external/abseil-cpp-20211102.0")
    '';
    doCheck = false;
    meta = { license = lib.licenses.mit; platforms = [ "aarch64-linux" ]; };
  };
  opencvTest = cuda10.backendStdenv.mkDerivation {
    pname = "nano-opencv-cuda-check";
    version = "1";
    src = ./framework-tests/opencv;
    nativeBuildInputs = [ pkgs.cmake pkgs.autoAddDriverRunpath ];
    buildInputs = [ opencv opencv.cxxdev ];
  };
  onnxTest = cuda10.backendStdenv.mkDerivation {
    pname = "nano-onnxruntime-cuda-check";
    version = "1";
    src = ./framework-tests/onnx;
    nativeBuildInputs = [ pkgs.python3 pkgs.makeWrapper ];
    buildInputs = [ legacy ];
    buildPhase = ''
      includeDir=$(dirname "$(find ${legacy}/include -name onnxruntime_cxx_api.h -print -quit)")
      test -n "$includeDir"
      "$CXX" -std=c++17 -O2 -I"$includeDir" check.cpp -L${legacy}/lib -lonnxruntime -o run-onnx-check
      python3 make_model.py add.onnx
    '';
    installPhase = ''
      mkdir -p "$out/bin" "$out/share"
      install -m755 run-onnx-check "$out/bin/"
      cp add.onnx check_profile.py "$out/share/"
      cat > "$out/bin/nano-onnxruntime-cuda-check" <<SCRIPT
#!${pkgs.runtimeShell}
set -euo pipefail
work=\$(mktemp -d)
trap 'rm -rf "\$work"' EXIT
cd "\$work"
unset LD_LIBRARY_PATH CUDA_HOME CUDA_PATH
export CUDA_CACHE_DISABLE=1
run=$out/bin/run-onnx-check
"\$run" "$out/share/add.onnx" | tee result.log
profile=\$(sed -n 's/^PROFILE=//p' result.log)
${pkgs.python3}/bin/python3 -I "$out/share/check_profile.py" "\$profile"
SCRIPT
      chmod +x "$out/bin/nano-onnxruntime-cuda-check"
    '';
  };
}
