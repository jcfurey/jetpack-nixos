# Optional upstream Python bindings to the two validated numeric CPU/GPU
# framework variants. Use Python 3.12 and NumPy 1.x for the old ORT ABI.
{ pkgs, frameworks, pybind11Src }:
let
  inherit (pkgs) lib;
  py = pkgs.python312Packages;
  python = py.python;
  # ARM user-mode emulation is not a valid CPU-feature/BLAS test host.
  # The standard Nixpkgs numpy_1 build passed 32,808 tests under QEMU,
  # but failed three feature/float32 Cholesky cases. Keep this variant
  # package-local and run the affected numerical checks on the Nano.
  numpy = py.numpy_1.overridePythonAttrs (_: {
    doCheck = false;
    doInstallCheck = false;
  });
in rec {
  opencvPython = py.toPythonModule ((frameworks.opencvRaw.override {
    enablePython = true;
    pythonPackages = py // { numpy = numpy; };
    enabledModules = [ "core" "cudev" "cudaarithm" "python3" ];
  }).overrideAttrs (old: {
    nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.patchelf ];
    pythonImportsCheck = [ "cv2" ];
    postFixup = (old.postFixup or "") + ''
      # CUDART is linked statically in OpenCV itself, so the driver
      # search path must be on libopencv_core, not merely on cv2.so.
      for file in "$out"/lib/libopencv_*.so.*; do
        if [ -f "$file" ] && [ ! -L "$file" ]; then
          patchelf --add-rpath /run/opengl-driver/lib "$file"
        fi
      done
    '';
  }));
  onnxPython = py.toPythonModule (frameworks.legacy.overrideAttrs (old: {
    pname = "nano-onnxruntime-cuda-python";
    nativeBuildInputs = builtins.filter (p: p != pkgs.python3) old.nativeBuildInputs
      ++ [ python numpy ];
    buildInputs = old.buildInputs ++ [ python numpy ];
    propagatedBuildInputs = [ numpy py.packaging py.coloredlogs ];
    cmakeFlags = builtins.filter (x: x != "-Donnxruntime_ENABLE_PYTHON=OFF") old.cmakeFlags ++ [
      "-Donnxruntime_ENABLE_PYTHON=ON"
      "-DPython_EXECUTABLE=${python}/bin/python3.12"
      "-DPython_ROOT_DIR=${python}"
      "-DPYBIND11_FINDPYTHON=ON"
    ];
    postPatch = old.postPatch + ''
      # The original pybind11 2.6.2 external download predates Python
      # 3.12. Use the compatible 2.13.6 source pinned by our existing
      # historical Nixpkgs input, avoiding a network fetch during build.
      cp -R --no-preserve=mode ${pybind11Src} cmake/external/nano-pybind11
      cat > cmake/external/pybind11.cmake <<'CMAKE'
add_subdirectory("''${CMAKE_CURRENT_LIST_DIR}/nano-pybind11" "''${CMAKE_CURRENT_BINARY_DIR}/nano-pybind11" EXCLUDE_FROM_ALL)
set(pybind11_lib pybind11::module)
CMAKE
    '';
    # CMake builds the actual upstream pybind11 extension and stages the
    # upstream Python package, including the CUDA provider beside it.
    buildPhase = ''
      runHook preBuild
      cmake --build . --target onnxruntime_pybind11_state --parallel "$NIX_BUILD_CORES"
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      site="$out/${python.sitePackages}"
      mkdir -p "$site" "$out/share/licenses"
      test -f onnxruntime/capi/onnxruntime_pybind11_state.so
      test -f onnxruntime/capi/libonnxruntime_providers_cuda.so
      cp -r onnxruntime "$site/"
      cp ../LICENSE ../ThirdPartyNotices.txt "$out/share/licenses/"
      runHook postInstall
    '';
  }));
  numpyEnv = python.withPackages (_: [ numpy ]);
  numpyCheckEnv = python.withPackages (_: [ numpy py.pytest py.hypothesis ]);
  numpyCheck = pkgs.writeShellApplication {
    name = "nano-numpy-compat-check";
    runtimeInputs = [ numpyCheckEnv pkgs.coreutils ];
    text = ''
      # Re-run the three exact tests that failed under ARM user-mode
      # emulation against the actual Cortex-A57 hardware.
      unset LD_LIBRARY_PATH CUDA_HOME CUDA_PATH
      numpyDir=$(python3 -I -c 'import numpy; print(numpy.__path__[0])')
      tmp=$(mktemp -d)
      trap 'rm -rf "$tmp"' EXIT
      cd "$tmp"
      timeout -k 5 120 python3 -I -m pytest -q -p no:cacheprovider \
        "$numpyDir/core/tests/test_cpu_features.py::Test_ARM_Features::test_features" \
        "$numpyDir/linalg/tests/test_linalg.py::TestCholesky::test_basic_property[float32-shape3]" \
        "$numpyDir/linalg/tests/test_linalg.py::TestCholesky::test_basic_property[float32-shape4]"
      echo NUMPY_NATIVE_COMPAT=PASS
    '';
  };
  opencvEnv = python.withPackages (_: [ opencvPython numpy ]);
  onnxEnv = python.withPackages (_: [ onnxPython numpy ]);
  env = python.withPackages (_: [ opencvPython onnxPython numpy ]);
  opencvCheck = pkgs.writeShellApplication {
    name = "nano-opencv-python-check";
    runtimeInputs = [ opencvEnv ];
    text = ''
      unset LD_LIBRARY_PATH CUDA_HOME CUDA_PATH
      export CUDA_CACHE_DISABLE=1
      exec python3 -I ${./framework-binding-tests/opencv_check.py}
    '';
  };
  onnxModel = pkgs.runCommand "nano-onnx-add-model" {
    nativeBuildInputs = [ python ];
  } ''
    python3 ${./framework-tests/onnx/make_model.py} "$out"
  '';
  onnxCheck = pkgs.writeShellApplication {
    name = "nano-onnxruntime-python-check";
    runtimeInputs = [ onnxEnv ];
    text = ''
      unset LD_LIBRARY_PATH CUDA_HOME CUDA_PATH
      export CUDA_CACHE_DISABLE=1
      exec python3 -I ${./framework-binding-tests/onnx_check.py} ${onnxModel}
    '';
  };
  combinedCheck = pkgs.writeShellApplication {
    name = "nano-framework-python-check";
    runtimeInputs = [ env ];
    text = ''
      unset LD_LIBRARY_PATH CUDA_HOME CUDA_PATH
      export CUDA_CACHE_DISABLE=1
      exec python3 -I - ${./framework-binding-tests/opencv_check.py} ${./framework-binding-tests/onnx_check.py} ${onnxModel} <<'PY'
import runpy
import sys
opencv, onnx, model = sys.argv[1:]
sys.argv = [opencv]
runpy.run_path(opencv, run_name="__main__")
sys.argv = [onnx, model]
runpy.run_path(onnx, run_name="__main__")
print("FRAMEWORK_PYTHON_COMBINED=PASS")
PY
    '';
  };
}
