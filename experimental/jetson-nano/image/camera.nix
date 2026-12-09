{ pkgs, lib, cuda11, graphics, video }:
let
  sources = builtins.fromJSON (builtins.readFile ./camera-sources.json)
    // builtins.fromJSON (builtins.readFile ./video-sources.json)
    // builtins.fromJSON (builtins.readFile ./cuda11-sources.json);
  deb = name: pkgs.fetchurl { inherit (sources.${name}) url sha256; };
  gst = pkgs.gst_all_1;
  runtime = pkgs.stdenv.mkDerivation {
    pname = "nano-r35-camera";
    version = "35.6.5";
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [ pkgs.dpkg pkgs.autoPatchelfHook pkgs.patchelfUnstable pkgs.python3 pkgs.python3.pkgs.pyelftools ];
    buildInputs = [
      pkgs.stdenv.cc.cc.lib pkgs.libglvnd pkgs.libx11 pkgs.gtk3 pkgs.cairo
      pkgs.glib pkgs.expat gst.gstreamer gst.gst-plugins-base
      cuda11.driver cuda11.toolkit graphics.driver video.media
    ];
    appendRunpaths = [ "$ORIGIN" "$ORIGIN/../lib" "${video.media}/lib"
      "${cuda11.driver}/lib" "${graphics.driver}/lib" ];
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/lib" "$out/bin" "$out/plugins" "$out/v4l2" "$out/share/licenses"
      dpkg-deb -x ${deb "nvidia-l4t-camera"} camera
      dpkg-deb -x ${deb "nvidia-l4t-core"} core
      dpkg-deb -x ${deb "nvidia-l4t-multimedia"} multimedia
      dpkg-deb -x ${deb "nvidia-l4t-gstreamer"} gstreamer
      # Include only the camera libraries, daemon, and capture plugins.
      # In particular, do not start the tuning daemon or import Debian services.
      cp camera/usr/lib/aarch64-linux-gnu/tegra/*.so "$out/lib/"
      cp camera/usr/sbin/nvargus-daemon "$out/bin/"
      for name in libnvfnet libnvfnetstoredefog libnvfnetstorehdfx libnvphs; do
        cp core/usr/lib/aarch64-linux-gnu/tegra/"$name.so" "$out/lib/"
      done
      cp -a multimedia/usr/lib/aarch64-linux-gnu/tegra/libnvdsbufferpool.so* "$out/lib/"
      cp gstreamer/usr/lib/aarch64-linux-gnu/gstreamer-1.0/libgstnvarguscamerasrc.so "$out/plugins/"
      ln -s ../lib/libv4l2_nvargus.so "$out/v4l2/libv4l2_nvargus.so"
      ln -s ${video.media}/v4l2/libv4l2_nvvideocodec.so "$out/v4l2/libv4l2_nvvideocodec.so"
      cp -r camera/var/nvidia/nvcam "$out/share/nvcam"
      for pair in camera:nvidia-l4t-camera core:nvidia-l4t-core multimedia:nvidia-l4t-multimedia gstreamer:nvidia-l4t-gstreamer; do
        tree="''${pair%:*}"; pkg="''${pair#*:}"
        cp "$tree/usr/share/doc/$pkg/copyright" "$out/share/licenses/$pkg-copyright"
      done
      cp camera/usr/share/doc/nvidia-tegra/{LICENSE.libnvargus,LICENSE.libnvcam_imageencoder,SOURCE.libv4l2_nvargus} "$out/share/licenses/"
      $CC -O2 -Wall -Wextra -shared -fPIC -DNANO_ARGUS_EGL='"${graphics.driver}/lib/libEGL_nvidia.so.0"' \
        -o "$out/lib/libnano-argus-egl-path.so" ${./camera-tests/egl_path.c} -ldl
      runHook postInstall
    '';
    preFixup = ''
      addAutoPatchelfSearchPath "$out/lib"
      # Apply after autoPatchelf; isolate the exact call sites used by Argus.
      postFixupHooks+=('
        remap=$(mktemp)
        echo dlopen nano_argus_dlopen > "$remap"
        for name in libnvscf libnvargus_socketclient libnvargus libnvargus_socketserver; do
          patchelf --clear-symbol-version dlopen --rename-dynamic-symbols "$remap" \
            --add-needed libnano-argus-egl-path.so "$out/lib/$name.so"
        done
        rm "$remap"
      ')
    '';
    meta = { license = lib.licenses.unfree; platforms = [ "aarch64-linux" ]; };
  };
  launcher = pkgs.writeShellApplication {
    name = "nano-camera-r35";
    runtimeInputs = [ video.launcher pkgs.coreutils pkgs.bash ];
    text = ''
      if [ "$#" -eq 0 ]; then
        echo "Usage: nano-camera-r35 PROGRAM [ARGUMENTS...]" >&2
        exit 2
      fi
      # The inner shell must expand the environment set by nano-r35-video.
      # shellcheck disable=SC2016
      exec nano-r35-video bash -c '
        export LD_LIBRARY_PATH="${runtime}/lib:$LD_LIBRARY_PATH"
        export GST_PLUGIN_PATH_1_0="${runtime}/plugins:$GST_PLUGIN_PATH_1_0"
        export GST_REGISTRY="''${NANO_CAMERA_REGISTRY:-''${XDG_CACHE_HOME:-$HOME/.cache}/gstreamer-1.0/registry.nano-camera-r35.bin}"
        export V4L2_PLUGIN_DIR="${runtime}/v4l2"
        exec "$@"
      ' nano-camera-r35 "$@"
    '';
  };
  headers = pkgs.runCommand "nano-r35-argus-headers-35.6.5" {
    nativeBuildInputs = [ pkgs.dpkg ];
    meta.license = lib.licenses.unfree;
  } ''
    dpkg-deb -x ${deb "nvidia-l4t-jetson-multimedia-api"} api
    mkdir -p "$out/include" "$out/share/licenses"
    cp -r api/usr/src/jetson_multimedia_api/argus/include/. "$out/include/"
    cp api/usr/share/doc/nvidia-l4t-jetson-multimedia-api/copyright "$out/share/licenses/"
  '';
  enumeration = pkgs.stdenv.mkDerivation {
    pname = "nano-argus-enumerate";
    version = "1";
    dontUnpack = true;
    buildInputs = [ runtime headers pkgs.libglvnd ];
    buildPhase = ''
      $CXX -std=c++14 -Wall -Wextra -O2 -I${headers}/include ${./camera-tests/enumerate.cpp} \
        -L${runtime}/lib -lnvargus_socketclient -o nano-argus-enumerate
    '';
    installPhase = "install -Dm755 nano-argus-enumerate $out/bin/nano-argus-enumerate";
  };
  check = pkgs.writeShellApplication {
    name = "nano-camera-check";
    runtimeInputs = [ launcher enumeration pkgs.coreutils pkgs.gnugrep ];
    text = ''
      case "''${1:-inspect}" in
        inspect)
          timeout -k 10 180 nano-camera-r35 gst-inspect-1.0 nvarguscamerasrc
          echo ARGUS_GSTREAMER_PLUGIN=PASS
          ;;
        enumerate)
          # Requires a separately started nvargus-daemon. Never starts capture.
          exec timeout -k 10 60 nano-camera-r35 nano-argus-enumerate
          ;;
        *) echo "Usage: nano-camera-check {inspect|enumerate}" >&2; exit 2 ;;
      esac
    '';
  };
in { inherit runtime launcher headers enumeration check; }
