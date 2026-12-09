{ pkgs, lib, cuda11, graphics }:
let
  sources = builtins.fromJSON (builtins.readFile ./video-sources.json);
  cudaSources = builtins.fromJSON (builtins.readFile ./cuda11-sources.json);
  sourceSet = sources // { inherit (cudaSources) nvidia-l4t-core nvidia-l4t-3d-core; };
  deb = name: pkgs.fetchurl { inherit (sourceSet.${name}) url sha256; };
  files = builtins.fromJSON (builtins.readFile ./video-library-manifest.json);
  names = lib.unique (map (entry: entry.package) files);
  gst = pkgs.gst_all_1;
  gstPackages = with gst; [ gstreamer gst-plugins-base gst-plugins-good gst-plugins-bad gst-plugins-ugly gst-libav ];
  gstPath = lib.concatMapStringsSep ":" (p: "${lib.getLib p}/lib/gstreamer-1.0") gstPackages;
  media = pkgs.stdenv.mkDerivation {
    pname = "nano-r35-video-libraries";
    version = "35.6.5-t210.2";
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [ pkgs.dpkg pkgs.autoPatchelfHook pkgs.python3 ];
    buildInputs = [
      pkgs.stdenv.cc.cc.lib pkgs.glib pkgs.expat pkgs.libglvnd pkgs.libx11 pkgs.libxext
      pkgs.libxcb pkgs.libdrm gst.gstreamer gst.gst-plugins-base
      cuda11.driver cuda11.toolkit graphics.driver
    ];
    appendRunpaths = [ "$ORIGIN" "$ORIGIN/../lib" ]
      ++ map (p: "${lib.getLib p}/lib") [ pkgs.libglvnd pkgs.libx11 pkgs.libxext pkgs.libxcb pkgs.libdrm
        cuda11.driver cuda11.toolkit graphics.driver ];
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/lib" "$out/plugins" "$out/v4l2" "$out/share/licenses"
      ${lib.concatMapStringsSep "\n" (name: ''
        mkdir "${name}"
        dpkg-deb -x ${deb name} "${name}"
        cp "${name}/usr/share/doc/${name}/copyright" "$out/share/licenses/${name}-copyright"
      '') names}
      # Only reviewed target-version libraries and three media plugins.
      # No camera services, Debian alternatives or maintainer scripts.
      ${lib.concatMapStringsSep "\n" (f: ''
        cp "${f.package}/${f.path}" "$out/${f.directory}/${f.name}"
        ${lib.concatMapStringsSep "\n" (alias: ''
          ln -s "${f.name}" "$out/${f.directory}/${alias}"
        '') f.aliases}
      '') files}
      chmod u+w "$out/lib/libnvvideo.so"
      python3 ${./video-tests/patch-h264-t210.py} "$out/lib/libnvvideo.so"
      $CC -O2 -Wall -Wextra -shared -fPIC -o "$out/lib/v4l2_plugin_dir.so" ${./video-tests/v4l2_plugin_dir.c} -ldl
      $CC -O2 -Wall -Wextra -shared -fPIC -o "$out/lib/vic_patch.so" ${./video-tests/vic_record.c} -ldl
      runHook postInstall
    '';
    preFixup = ''
      addAutoPatchelfSearchPath "$out/lib"
    '';
    meta = { license = lib.licenses.unfree; platforms = [ "aarch64-linux" ]; };
  };
  launcher = pkgs.writeShellApplication {
    name = "nano-r35-video";
    runtimeInputs = gstPackages ++ [ pkgs.coreutils pkgs.gnugrep ];
    text = ''
      if [ "$#" -eq 0 ]; then
        echo "Usage: nano-r35-video PROGRAM [ARGUMENTS...]" >&2
        exit 2
      fi
      # The H.264 compatibility patch is specific to the original Tegra210.
      if ! tr '\0' '\n' < /proc/device-tree/compatible | grep -qx 'nvidia,tegra210'; then
        echo "The patched video profile is only for Tegra210." >&2
        exit 1
      fi
      # Local media process profile with the same R35 driver as CUDA 11.
      unset GST_PLUGIN_PATH GST_PLUGIN_SYSTEM_PATH GST_PLUGIN_PATH_1_0 GST_PLUGIN_SYSTEM_PATH_1_0
      unset __EGL_VENDOR_LIBRARY_DIRS V4L2_PLUGIN_ROOT
      export LD_LIBRARY_PATH="${media}/lib:${cuda11.driver}/lib:${graphics.driver}/lib:${cuda11.toolkit}/lib"
      export LD_PRELOAD="${media}/lib/v4l2_plugin_dir.so:${media}/lib/vic_patch.so"
      export V4L2_PLUGIN_DIR="${media}/v4l2"
      export __EGL_VENDOR_LIBRARY_FILENAMES="${graphics.driver}/share/glvnd/egl_vendor.d/10_nvidia.json"
      export GST_PLUGIN_PATH_1_0="${media}/plugins"
      export GST_PLUGIN_SYSTEM_PATH_1_0="${gstPath}"
      cache="''${XDG_CACHE_HOME:-$HOME/.cache}/gstreamer-1.0"
      mkdir -p "$cache"
      export GST_REGISTRY="''${NANO_VIDEO_REGISTRY:-$cache/registry.nano-r35.bin}"
      export VIC_PATCH="''${VIC_PATCH-fix}"
      exec "$@"
    '';
  };
  check = pkgs.writeShellApplication {
    name = "nano-video-check";
    runtimeInputs = gstPackages ++ [ launcher pkgs.python3 pkgs.coreutils pkgs.gnugrep pkgs.gnused pkgs.gawk ];
    text = ''
      export NANO_GST_SYSTEM_PATH="${gstPath}"
      export NANO_VIDEO_R35_ROOT="${media}"
      export NANO_VIDEO_R35_ALLOWED="${cuda11.driver}:${graphics.driver}:${cuda11.toolkit}"
      exec ${pkgs.bash}/bin/bash ${./video-tests}/video_check.sh "$@"
    '';
  };
in { inherit media launcher check gstPackages; }
