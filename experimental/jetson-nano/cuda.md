# Standard Nixpkgs CUDA packages on the original Nano

The original Nano's SM 5.3 Maxwell GPU and R35.6.5 compatibility driver
are not compatible with arbitrary modern CUDA packages. The Nano overlay
selects a dedicated **CUDA 11.4.315** Nixpkgs scope, including the 11.4.298
runtime and 11.4.300 NVRTC. It adds the missing Tegra X1 capability to the
pinned Nixpkgs CUDA database, selects the embedded `linux-aarch64` redist
platform (not SBSA), and uses the pinned GCC 11 compiler with the current
Nixpkgs libc, binutils and libstdc++ runtime. Only a compiler option not
implemented by GCC 11 is excluded from its hardening flag set.

The core component packages are derived from the same pinned vendor DEBs
used by the existing independently validated board toolkit. The remaining
CUDA 11.4 component hashes come from the repository's pinned JetPack 5
common Debian inventory. No vendor scripts are executed. The splayed
scope uses ordinary Nixpkgs CUDA setup/stub-removal hooks and CMake
toolkit discovery. The compiler's profile links to the split runtime
library path rather than retaining the compiler in a normal application's
runtime closure.

## Use in NixOS

The default Nano configuration keeps package-set-wide CUDA disabled, to
avoid unrequested rebuilds and modern CUDA assumptions. One can already
use the selected standard CUDA scope. To opt in to CUDA in packages that
consult Nixpkgs' `config.cudaSupport`, add to the Nano configuration:

```nix
{ pkgs, ... }: {
  hardware.nvidia-jetpack.configureCuda = true;
  environment.systemPackages = [
    pkgs.cudaPackages.saxpy
  ];
}
```

This selects exactly SM 5.3, sets `cudaForwardCompat = false` and
selects CUDA 11.4. CMake architecture `53` emits SM 5.3 SASS and
compute_53 PTX, with no other GPU architecture targets. The headless board's original CUDA, graphics and
multimedia packages are unchanged. With a separately instantiated or
read-only Nixpkgs instance, use the helper:

```nix
let
  args = jetpack.lib.nixpkgsArgsFor {
    majorVersion = "5";
    socType = "t210";
  };
  pkgs = import nixpkgs {
    system = "aarch64-linux";
    inherit (args) overlays;
    config = args.config // {
      allowUnfree = true;
      cudaSupport = true;
    };
  };
in pkgs.cudaPackages.saxpy
```

The scope is also exposed at `pkgs.nvidia-jetpack.cudaPackages`. On an ARM64
Nix machine, the root flake exports standalone acceptance packages:

```sh
nix build .#nano-cuda-saxpy
nix build .#nano-cuda-scope-check
nix build .#nano-cuda-scoped-toolkit
nix build .#nano-pycuda-check
```

Like the rest of the Nano userspace, these packages require native ARM64
builds or ARM64 user-mode emulation on the host. The acceptance executables
must run on the real GPU, not in the emulator.

## Scope and limitations

- Use `cudaPackages.backendStdenv`, `cuda_nvcc` as a native build input,
  the required individual CUDA components as build inputs, and
  `cudaPackages.flags.cmakeCudaArchitecturesString` for CMake. The pinned
  Nixpkgs SAXPY package is an example of the conventional API.
- The scope includes CUDA runtime, driver development stub, NVCC, CCCL,
  NVRTC, cuBLAS, cuFFT, cuRAND, cuSOLVER, cuSPARSE, NPP, NVTX, profiler
  API headers and several compiler inspection tools. Math components
  currently include shared libraries, not every optional static archive.
  It preserves the existing validated cuDNN 8.6 and TensorRT 8.5.2
  board packages. The merged compatibility toolkit supports consumers
  expecting an integrated CUDA root.
- The driver stub is for linking only. The board uses the real R35
  driver and the usual NixOS graphics driver path, not desktop NVML,
  CUDA compatibility packages, or a modern SBSA driver.
- This is a **bounded compatibility scope**, not a promise that every
  current Nixpkgs CUDA consumer builds on a Maxwell GPU. Projects
  requiring newer CUDA, GPU architectures, CUDA libraries not packaged
  here, or features absent from Tegra210 need their own compatible
  version/recipe. Modern framework, profiler and container support
  remain separate work.

## Hardware acceptance

The pinned Nixpkgs SAXPY package ran unchanged with zero numerical error,
and `nano-cuda-scope-check` passed all seven numeric library/JIT checks.
The standard Nixpkgs `python3Packages.pycuda` (2026.1) also built with
the merged toolkit and passed runtime compilation and execution of a
32-element SM 5.3 numeric kernel through Python 3.13/NumPy, with the
real Tegra driver. Runtime compilation intentionally needs the compiler
closure; the two ahead-of-time compiled CMake consumers do not.

See [the validation record](validation.md#standard-nixpkgs-cuda-package-scope--2026-12-09).
