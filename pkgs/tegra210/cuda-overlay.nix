# Only composed into the original Nano overlay. Construct an ordinary
# Nixpkgs CUDA package scope, not a parallel set of ad-hoc aliases.
final: prev:
let
  inherit (prev) lib;
  nativeNano = prev.stdenv.hostPlatform.system == "aarch64-linux"
    && prev.stdenv.buildPlatform.system == "aarch64-linux";
  # GCC 11 predates -fstrict-flex-arrays. Describe only that unsupported
  # option to the current cc-wrapper; keep all other hardening and the
  # Nixpkgs CUDA backend's normal useLibsFrom modern libstdc++ mechanism.
  oldGcc = final.nvidia-jetpack-nano.cuda11.hostCompiler.cc;
  gcc11 = final.wrapCCWith {
    cc = oldGcc // {
      hardeningUnsupportedFlags = (oldGcc.hardeningUnsupportedFlags or [])
        ++ [ "strictflexarrays1" "strictflexarrays3" ];
    };
  };
  scope = final.callPackage final._cuda.bootstrapData.cudaPackagesPath {
    manifests.cuda.release_label = "11.4.315";
  };
in
lib.optionalAttrs nativeNano {
  # The pinned Nixpkgs database has Maxwell 5.0/5.2 but not Tegra X1.
  _cuda = prev._cuda.extend (_: old: {
    bootstrapData = lib.recursiveUpdate old.bootstrapData {
      cudaCapabilityToInfo."5.3" = {
        archName = "Maxwell";
        cudaCapability = "5.3";
        isJetson = true;
        isArchitectureSpecific = false;
        isFamilySpecific = false;
        minCudaMajorMinorVersion = "11.4";
        maxCudaMajorMinorVersion = "11.4";
        dontDefaultAfterCudaMajorMinorVersion = null;
      };
      # The Nano has a validated GCC 11 wrapper against the current libc.
      nvccCompatibilities."11.4".gcc.maxMajorVersion = "11";
    };
    extensions = old.extensions ++ [
      (cuda: oldCuda:
        lib.optionalAttrs (oldCuda.cudaMajorMinorPatchVersion == "11.4.315") (
          let
            components = import ./cuda-components.nix { pkgs = final; nano = final.nvidia-jetpack-nano; cudaPackages = cuda; };
            toolkit = final.symlinkJoin {
              pname = "nano-cuda-merged";
              version = "11.4.315";
              paths = with components; [
                cuda_nvcc cuda_cudart cuda_cccl cuda_nvrtc libcublas libcufft
                libcurand libcusparse libcusolver libnpp cuda_nvtx cuda_profiler_api
                cuda_cuobjdump cuda_nvdisasm cuda_nvprune
              ];
              passthru = { cc = cuda.backendStdenv.cc; lib = toolkit; };
              meta.license = lib.licenses.unfree;
            };
          in components // {
            cudatoolkit = toolkit;
            cuda_compat = null;
          }
        ))
    ];
  });
  gcc11Stdenv = final.overrideCC final.stdenv gcc11;
  cudaPackages_11_4 = scope;
  cudaPackages_11 = final.cudaPackages_11_4;
  cudaPackages = final.cudaPackages_11_4;
}
