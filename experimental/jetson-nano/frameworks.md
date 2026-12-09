# Optional CUDA framework compatibility packages

The Nano scope's CUDA 11.4.315 compiler, Maxwell SM 5.3 architecture and
R35.6.5/cuDNN 8 userspace are deliberately pinned. A current framework may
expect a newer CUDA compiler, cuDNN major version or GPU. These optional
packages do not replace the default Nixpkgs OpenCV or ONNX Runtime, and do
not modify the board's default generation.

## Package selection

| Package | Scope |
|---|---|
| `nano-opencv-cuda-numeric` | OpenCV 4.13.0, with core, cudev and cudaarithm |
| `nano-onnxruntime-cuda-legacy` | ONNX Runtime 1.12.1 shared C++ library and CUDA execution provider |
| `nano-opencv-cuda-check` | Small synthetic matrix addition and multiplication |
| `nano-onnxruntime-cuda-check` | A generated single-node arithmetic ONNX graph and CPU-fallback detection |

The OpenCV package is a bounded numeric subset of the actual pinned
Nixpkgs package, not a complete build of all OpenCV modules. Optional
downloads for unused G-API and KleidiCV are disabled. The C++ package excludes Python bindings, video and other modules; the separate Python variant below adds the upstream cv2 module. Because OpenCV statically
links the CUDA runtime, the packaged OpenCV shared libraries carry
`/run/opengl-driver/lib` in their own RUNPATH for driver discovery. The
multi-output CMake and pkg-config metadata points at the corrected
package outputs, so consumers do not need a custom library-path
environment.

The current ONNX Runtime CUDA package cannot simply substitute for
the older library: its CUDA and cuDNN dependencies are newer than
the validated Nano stack. See the upstream
[CUDA execution provider compatibility table](https://onnxruntime.ai/docs/execution-providers/CUDA-ExecutionProvider.html).
The separate 1.12.1 source and Abseil input hashes are taken from the
archived [Nixpkgs 22.11 ONNX Runtime recipe](https://github.com/NixOS/nixpkgs/blob/nixos-22.11/pkgs/development/libraries/onnxruntime/default.nix).
The older release is unsupported upstream and is intended for this
experimental compatibility work with trusted, locally generated test
models. It does not imply current ONNX operator or arbitrary model
compatibility, security maintenance, or Python bindings.

## Hardware validation

The OpenCV 4.13.0 numeric subset and an independent CMake consumer
were built from source. On the physical P3450 B01, the checker
identified NVIDIA Tegra X1 (SM 5.3), and both matrix addition and
matrix multiplication passed with `LD_LIBRARY_PATH`, `CUDA_HOME`
and `CUDA_PATH` unset. The corrected library paths were confirmed
with `ldd`, with no missing libraries or compiler in the runtime
closure.

ONNX Runtime 1.12.1 and its CUDA provider built from source. The
independent C++ checker and generated IR 8/opset 13 Add graph ran
on the physical Nano, with the exact expected arithmetic result.
The runtime profile identified the Add node's execution provider
as CUDAExecutionProvider, rather than a CPU fallback. The checker
used no custom library-path variables. The CUDA provider resolved
the pinned split CUDA libraries and the existing cuDNN 8.6 package
without missing libraries or stubs. Its closure retains the existing
cuDNN dependency on the original merged toolkit; no additional
compiler closure was transferred. This is a single-operator
hardware check, not a general model-compatibility certification.

Both checkers have separate on-device GC roots; the default
generation 14 remains unchanged and running.

## Compiler compatibility

The working default Nano CUDA backend remains GCC 11.5.0. More complex
CUDA sources including std::function exposed a CUDA 11.4 NVCC parser
failure with GCC 11's standard-library headers. The framework packages
select a package-local CUDA scope using GCC 10.5.0 from the **same pinned
historical Nixpkgs input** as the existing GCC 11 compiler. It uses current
Nixpkgs libc/binutils and the standard CUDA backend's modern libstdc++
runtime mechanism. The already tested CUDA library versions and SM 5.3
flags are unchanged.

## Building

From the repository on an ARM64 Nix system (or a build host with ARM64
user-mode emulation):

```sh
nix build .#nano-opencv-cuda-check
nix build .#nano-onnxruntime-cuda-check
```

The C++ acceptance programs require the actual Nano GPU; they are not
run in the emulator. The ONNX test requires the numerical result to match
and the runtime profile to show the arithmetic operator was assigned to
CUDAExecutionProvider. Merely detecting the existence of the GPU
provider or receiving a CPU fallback result is not considered a pass.

The NixOS package-set attributes are also available under
`pkgs.nvidia-jetpack.frameworks`: `opencv`, `legacy`, `opencvTest`,
and `onnxTest`. No world-wide framework-version or compiler override is
performed.


## Optional Python bindings (hardware-validated numeric subset)

The aarch64 packages `nano-opencv-python`,
`nano-onnxruntime-python`, and `nano-framework-python-env`
select Python 3.12 and NumPy 1.26.4. The current NumPy 2 ABI is
not selected for the legacy ONNX Runtime extension. OpenCV uses
the standard package's upstream cv2 binding generator and
the same numeric modules. ONNX Runtime uses its upstream pybind11
module, with pybind11 2.13.6 from the existing historical Nixpkgs
pin for Python 3.12 compatibility; its Python packaging does not
replace the validated C++ packages or the global Python package
set. Both binding-specific hardware acceptance packages use the
same synthetic matrix and generated Add-graph checks.

The standard pinned Nixpkgs NumPy 1.26.4 source build passed
32,808 tests under ARM emulation but failed the ARM CPU-feature
probe and two float32 Cholesky cases. The isolated bindings
environment builds that same source package without the
emulated test phase. The separately packaged
`nano-numpy-compat-check` re-runs those exact three tests on
the real Cortex-A57 CPU, where all three passed. This is not a
claim that the complete NumPy suite has been run natively.

Both upstream bindings built and passed on the physical Nano.
The shared Python environment reports Python 3.12.13,
OpenCV 4.13.0, ONNX Runtime 1.12.1 and NumPy 1.26.4.
In the same Python interpreter, cv2 CUDA addition and GEMM
matched NumPy, and the ONNX Add graph matched its expected
values with the execution profile showing CUDAExecutionProvider.
All checks ran as the ordinary video-group user with CUDA and
custom library-path variables unset.

```sh
nix build .#nano-framework-python-env
./result/bin/python3 -c 'import cv2, onnxruntime, numpy; print(cv2.__version__, onnxruntime.__version__, numpy.__version__)'
nix build .#nano-framework-python-check
./result/bin/nano-framework-python-check
```

The individual check packages are `nano-opencv-python-check` and
`nano-onnxruntime-python-check`. The C++ framework packages remain
independent, and enabling Wayland does not install the Python
environment. The OpenCV bindings cover only the selected numeric
modules; the full upstream typing-stub generator reports absent
modules in this reduced build, so a complete stub set is not
provided. The ONNX Runtime Python package uses the actual upstream
CMake-staged module, not a PyPI wheel. Its CUDA provider retains
a RUNPATH dependency on the pinned merged toolkit (including
the package-local compiler closure), as well as cuDNN 8.6. Real
libraries resolve without stubs or missing dependencies. The
legacy ONNX release remains experimental, not a modern
arbitrary-model or security-support guarantee.
