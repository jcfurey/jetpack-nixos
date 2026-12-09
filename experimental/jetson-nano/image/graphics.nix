{ pkgs, lib, cuda11 }:
let
  sources = builtins.fromJSON (builtins.readFile ./cuda11-sources.json);
  deb = name: pkgs.fetchurl { inherit (sources.${name}) url sha256; };
  driver = pkgs.stdenvNoCC.mkDerivation {
    pname = "nano-graphics-driver";
    version = "35.6.5";
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [ pkgs.dpkg pkgs.autoPatchelfHook pkgs.patchelfUnstable ];
    buildInputs = [
      cuda11.driver pkgs.stdenv.cc.cc.lib pkgs.libglvnd
      pkgs.libx11 pkgs.libxext pkgs.libxcb pkgs.libdrm
    ];
    # Several of the EGL/GL/Vulkan backend libraries are opened dynamically
    # rather than listed in DT_NEEDED. No global LD_LIBRARY_PATH is needed.
    appendRunpaths = [ "$ORIGIN" "${cuda11.driver}/lib" ]
      ++ map (p: "${lib.getLib p}/lib") [ pkgs.libglvnd pkgs.libx11 pkgs.libxext pkgs.libxcb pkgs.libdrm ];
    installPhase = ''
      runHook preInstall
      dpkg-deb -x ${deb "nvidia-l4t-core"} core
      dpkg-deb -x ${deb "nvidia-l4t-3d-core"} gl
      corelib=core/usr/lib/aarch64-linux-gnu/tegra
      gllib=gl/usr/lib/aarch64-linux-gnu/tegra
      egllib=gl/usr/lib/aarch64-linux-gnu/tegra-egl
      mkdir -p "$out/lib" "$out/share/glvnd/egl_vendor.d" "$out/share/vulkan/icd.d" "$out/share/licenses"
      cp -a "$corelib"/lib{nvdc,nvimp,nvll}.so "$corelib/libnvidia-tls.so.35.6.5" "$out/lib/"
      cp -a "$gllib/libGLX_nvidia.so.0" "$gllib"/libnvidia-{glcore,eglcore,glsi,glvkspirv,rmapi-tegra,rtcore}.so.35.6.5 "$out/lib/"
      cp -a "$egllib"/lib{EGL_nvidia.so.0,GLESv1_CM_nvidia.so.1,GLESv2_nvidia.so.2} "$out/lib/"
      cp "$gllib/nvidia_icd.json" "$out/share/vulkan/icd.d/nvidia_icd.json"
      cp "$egllib/nvidia.json" "$out/share/glvnd/egl_vendor.d/10_nvidia.json"
      substituteInPlace "$out/share/vulkan/icd.d/nvidia_icd.json" \
        --replace-fail '"libGLX_nvidia.so.0"' "\"$out/lib/libGLX_nvidia.so.0\""
      substituteInPlace "$out/share/glvnd/egl_vendor.d/10_nvidia.json" \
        --replace-fail '"libEGL_nvidia.so.0"' "\"$out/lib/libEGL_nvidia.so.0\""
      # Upstream jetpack-nixos' 3d-core approach: NvOsLibraryLoad calls
      # dlopen from libnvos, whose RUNPATH is otherwise compute-only.
      # Use a separate SONAME and rename the loader symbol in just this
      # graphics closure. Keep the existing CUDA driver byte-identical.
      cp "$corelib/libnvos.so" "$out/lib/libnvos_3d.so"
      chmod u+w "$out/lib/"*
      printf '%s\n' 'NvOsLibraryLoad NvOsLibraryLoad_3d' > remap
      ${lib.getExe pkgs.patchelfUnstable} --set-soname libnvos_3d.so "$out/lib/libnvos_3d.so"
      for file in "$out/lib/"*.so*; do
        ${lib.getExe pkgs.patchelfUnstable} --rename-dynamic-symbols remap --replace-needed libnvos.so libnvos_3d.so "$file"
      done
      cp core/usr/share/doc/nvidia-l4t-core/copyright "$out/share/licenses/nvidia-l4t-core-copyright"
      cp gl/usr/share/doc/nvidia-l4t-3d-core/copyright "$out/share/licenses/nvidia-l4t-3d-core-copyright"
      runHook postInstall
    '';
    meta = { license = lib.licenses.unfree; platforms = [ "aarch64-linux" ]; };
  };
  eglCheck = pkgs.writeShellApplication {
    name = "nano-egl-check";
    runtimeInputs = [ pkgs.python3 pkgs.coreutils ];
    text = ''
      # Exercise ordinary NixOS loader discovery, not a forced ICD or a
      # hand-built library search path. The selected vendor must be NVIDIA.
      unset DISPLAY WAYLAND_DISPLAY LD_LIBRARY_PATH __EGL_VENDOR_LIBRARY_FILENAMES __EGL_VENDOR_LIBRARY_DIRS
      export __GL_SHADER_DISK_CACHE=0 CUDA_CACHE_DISABLE=1
      echo "===== OpenGL ES / EGL + CUDA coexistence ====="
      timeout -k 10 180 python3 -I ${./graphics-tests/egl_probe.py} \
        --egl ${pkgs.libglvnd}/lib/libEGL.so.1 --cuda ${cuda11.driver}/lib/libcuda.so.1 \
        --lib-root ${driver} --lib-root ${cuda11.driver}
      echo "===== Desktop OpenGL / EGL ====="
      timeout -k 10 180 python3 -I ${./graphics-tests/egl_probe.py} --desktop \
        --egl ${pkgs.libglvnd}/lib/libEGL.so.1 --lib-root ${driver} --lib-root ${cuda11.driver}
      echo EGL_CHECK=PASS
    '';
  };
  vulkanCheck = pkgs.writeShellApplication {
    name = "nano-vulkan-check";
    runtimeInputs = [ pkgs.python3 pkgs.coreutils ];
    text = ''
      unset DISPLAY WAYLAND_DISPLAY LD_LIBRARY_PATH VK_DRIVER_FILES VK_ICD_FILENAMES VK_ADD_DRIVER_FILES
      export __GL_SHADER_DISK_CACHE=0
      exec timeout -k 10 180 python3 -I ${./graphics-tests/vk_probe.py} \
        --vulkan ${pkgs.vulkan-loader}/lib/libvulkan.so.1 \
        --lib-root ${driver} --lib-root ${cuda11.driver}
    '';
  };
  # Build a native Vulkan graphics client and compile its GLSL to SPIR-V.
  renderBinary = pkgs.stdenv.mkDerivation {
    pname = "nano-vulkan-render-probe";
    version = "1";
    src = ./graphics-tests;
    nativeBuildInputs = [ pkgs.glslang ];
    buildInputs = [ pkgs.vulkan-headers pkgs.vulkan-loader ];
    buildPhase = ''
      runHook preBuild
      glslangValidator -V --target-env vulkan1.0 offscreen.vert -o offscreen.vert.spv
      glslangValidator -V --target-env vulkan1.0 offscreen.frag -o offscreen.frag.spv
      $CC -std=c11 -Wall -Wextra -Werror -O2 vk_render_check.c -lvulkan -o vk_render_check
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/bin" "$out/share/nano-vulkan-render"
      cp vk_render_check "$out/bin/"
      cp offscreen.*.spv "$out/share/nano-vulkan-render/"
      runHook postInstall
    '';
  };
  renderCheck = pkgs.writeShellApplication {
    name = "nano-vulkan-render-check";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      unset DISPLAY WAYLAND_DISPLAY LD_LIBRARY_PATH VK_DRIVER_FILES VK_ICD_FILENAMES VK_ADD_DRIVER_FILES
      exec timeout -k 10 90 ${renderBinary}/bin/vk_render_check \
        ${renderBinary}/share/nano-vulkan-render/offscreen.vert.spv \
        ${renderBinary}/share/nano-vulkan-render/offscreen.frag.spv
    '';
  };
in { inherit driver eglCheck vulkanCheck renderCheck; }
