# Splayed CUDA 11.4 components for the standard Nixpkgs CUDA scope.
# The already validated, monolithic board toolkit remains unchanged.
{ pkgs, nano, cudaPackages }:
let
  inherit (pkgs) lib;
  inherit (nano.cuda11) driver;
  hostCompiler = cudaPackages.backendStdenv.cc;
  image = ../../experimental/jetson-nano/image;
  cudaSources = builtins.fromJSON (builtins.readFile (image + "/cuda11-sources.json"));
  inferenceSources = builtins.fromJSON (builtins.readFile (image + "/inference-sources.json"));
  commonSources = (builtins.fromJSON (builtins.readFile ../../sourceinfo/r35.7-debs.json)).common;
  source = name:
    cudaSources.${name} or (inferenceSources.${name} or (
      let entry = commonSources.${name}; in {
        inherit (entry) sha256 version;
        url = "https://repo.download.nvidia.com/jetson/common/${entry.filename}";
      }));
  deb = name: pkgs.fetchurl { inherit (source name) url sha256; };
  versionOf = name: lib.head (lib.splitString "-" (source name).version);

  # NVIDIA's Debian packages have either a toolkit target directory or the
  # distro multiarch layout. Normalize both without executing maintainer
  # scripts. Only the cudart package includes the link-time driver stub.
  component = {
    name, packages, dependencies ? [], extra ? "", keepStatic ? false,
    compiler ? false, propagatedBuildInputs ? [], version ? versionOf (lib.head packages)
  }: pkgs.stdenvNoCC.mkDerivation {
    pname = "cuda11.4-${name}";
    inherit version propagatedBuildInputs;
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [
      pkgs.dpkg pkgs.autoPatchelfHook pkgs.makeWrapper pkgs.lndir
      # Explicit Python dependency also works in emulated ARM64 builds where
      # the wrapped Python environment can lose its original argv[0].
      pkgs.python3 pkgs.python3.pkgs.pyelftools
    ];
    buildInputs = [ pkgs.stdenv.cc.cc.lib pkgs.zlib driver ] ++ dependencies;
    appendRunpaths = [ "$ORIGIN" "${driver}/lib" ] ++ map (p: "${p}/lib") dependencies;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out"/{include,lib,bin,share/licenses,nix-support}
      ${lib.concatMapStringsSep "\n" (pkg: ''
        mkdir tree
        dpkg-deb -x ${deb pkg} tree
        root=tree/usr/local/cuda-11.4
        target="$root/targets/aarch64-linux"
        for dir in "$target/include" tree/usr/include/aarch64-linux-gnu; do
          if [ -d "$dir" ]; then cp -a "$dir/." "$out/include/"; fi
        done
        if [ -d "$root/bin" ]; then cp -a "$root/bin/." "$out/bin/"; fi
        for dir in "$target/lib" tree/usr/lib/aarch64-linux-gnu; do
          if [ -d "$dir" ]; then
            find "$dir" -maxdepth 1 \( -type f -o -type l \) \
              \( -name 'lib*.so*' ${lib.optionalString keepStatic "-o -name 'lib*.a'"} \) \
              -exec cp -a -t "$out/lib" {} +
          fi
        done
        ${lib.optionalString (name == "cuda_cudart") ''
          if [ -d "$target/lib/stubs" ]; then cp -a "$target/lib/stubs" "$out/lib/"; fi
        ''}
        ${lib.optionalString compiler ''
          if [ -d "$root/nvvm" ]; then cp -a "$root/nvvm" "$out/"; fi
        ''}
        if [ -d tree/usr/share/doc/${pkg} ]; then
          cp -a tree/usr/share/doc/${pkg} "$out/share/licenses/${pkg}"
        fi
        rm -rf tree
      '') packages}
      ${extra}
      echo "${name}-out" > "$out/nix-support/include-in-cudatoolkit-root"
      if find "$out" -xtype l | grep -q .; then
        find "$out" -xtype l
        exit 1
      fi
      runHook postInstall
    '';
    postFixup = lib.optionalString compiler ''
      wrapProgram "$out/bin/nvcc" \
        --argv0 "$out/bin/nvcc" \
        --add-flags "-ccbin ${hostCompiler}/bin/g++ -allow-unsupported-compiler" \
        --prefix PATH : "${lib.makeBinPath [ hostCompiler pkgs.binutils pkgs.coreutils ]}" \
        --prefix LD_LIBRARY_PATH : "$out/lib:${driver}/lib"
    '';
    meta = {
      license = lib.licenses.unfree;
      platforms = [ "aarch64-linux" ];
      available = true;
    };
  };
  math = name: dependencies: component {
    inherit name dependencies;
    packages = [ "${name}-11-4" "${name}-dev-11-4" ];
  };
in rec {
  cuda_cccl = component { name = "cuda_cccl"; packages = [ "cuda-cccl-11-4" ]; };
  cuda_cudart = component {
    name = "cuda_cudart";
    packages = [ "cuda-cudart-11-4" "cuda-cudart-dev-11-4" "cuda-driver-dev-11-4" ];
    keepStatic = true;
    # Do not expose a versioned stub as the real driver at runtime.
    propagatedBuildInputs = [ cuda_cccl cudaPackages.removeStubsFromRunpathHook ];
  };
  cuda_nvrtc = component {
    name = "cuda_nvrtc";
    packages = [ "cuda-nvrtc-11-4" "cuda-nvrtc-dev-11-4" ];
    dependencies = [ cuda_cudart ];
  };
  cuda_nvcc = component {
    name = "cuda_nvcc";
    packages = [ "cuda-nvcc-11-4" ];
    compiler = true;
    keepStatic = true;
    dependencies = [ cuda_cudart ];
    propagatedBuildInputs = [ cudaPackages.setupCudaHook ];
    extra = ''
      # nvcc, CMake and older consumers expect the vendor-relative target
      # layout. Populate it from the matching split headers and libraries.
      lndir -silent ${cuda_cccl}/include "$out/include"
      lndir -silent ${cuda_cudart}/include "$out/include"
      # Keep runtime libraries at their own store paths. If they were
      # linked through the NVCC tree, CMake would put the compiler path
      # into application RUNPATH and retain all build tools at runtime.
      substituteInPlace "$out/bin/nvcc.profile" \
        --replace-fail '$(TOP)/$(_TARGET_DIR_)/lib$(_TARGET_SIZE_)/stubs' "${cuda_cudart}/lib/stubs" \
        --replace-fail '$(TOP)/$(_TARGET_DIR_)/lib$(_TARGET_SIZE_)' "${cuda_cudart}/lib"
      mkdir -p "$out/targets/aarch64-linux"
      ln -s ../../include "$out/targets/aarch64-linux/include"
      ln -s ../../lib "$out/targets/aarch64-linux/lib"
      ln -s lib "$out/lib64"
    '';
  };
  libcublas = math "libcublas" [ cuda_cudart ];
  libcufft = math "libcufft" [ cuda_cudart ];
  libcurand = math "libcurand" [ cuda_cudart ];
  libcusparse = math "libcusparse" [ cuda_cudart ];
  libcusolver = math "libcusolver" [ cuda_cudart libcublas libcusparse ];
  libnpp = math "libnpp" [ cuda_cudart ];
  cuda_profiler_api = component { name = "cuda_profiler_api"; packages = [ "cuda-profiler-api-11-4" ]; };
  cuda_nvtx = component { name = "cuda_nvtx"; packages = [ "cuda-nvtx-11-4" ]; };
  cuda_cuobjdump = component { name = "cuda_cuobjdump"; packages = [ "cuda-cuobjdump-11-4" ]; };
  cuda_nvdisasm = component { name = "cuda_nvdisasm"; packages = [ "cuda-nvdisasm-11-4" ]; };
  cuda_nvprune = component { name = "cuda_nvprune"; packages = [ "cuda-nvprune-11-4" ]; };

  # Reuse the exact previously hardware-validated board packages for the
  # higher-level inference components, not modern SBSA/cuDNN 9 packages.
  inherit (nano.inference) cudnn tensorrt;
}
