{ pkgs, lib, cuda11, graphics }:
let
  sources = builtins.fromJSON (builtins.readFile ./wayland-sources.json)
    // builtins.fromJSON (builtins.readFile ./cuda11-sources.json);
  deb = name: pkgs.fetchurl { inherit (sources.${name}) url sha256; };
  platforms = pkgs.stdenvNoCC.mkDerivation {
    pname = "nano-r35-wayland-platforms";
    version = "35.6.5";
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [ pkgs.dpkg pkgs.autoPatchelfHook ];
    buildInputs = [
      pkgs.wayland pkgs.libdrm pkgs.libgbm pkgs.stdenv.cc.cc.lib
      graphics.driver cuda11.driver
    ];
    appendRunpaths = [ "$ORIGIN" "${graphics.driver}/lib" "${cuda11.driver}/lib" ];
    installPhase = ''
      runHook preInstall
      dpkg-deb -x ${deb "nvidia-l4t-wayland"} wayland
      dpkg-deb -x ${deb "nvidia-l4t-gbm"} gbm
      mkdir -p "$out/lib/gbm" "$out/share/egl/egl_external_platform.d" "$out/share/licenses"
      cp -a wayland/usr/lib/aarch64-linux-gnu/tegra/libnvidia-egl-wayland.so* "$out/lib/"
      cp -a gbm/usr/lib/aarch64-linux-gnu/tegra/libnvidia-egl-gbm.so* \
        gbm/usr/lib/aarch64-linux-gnu/tegra/libnvidia-allocator.so* "$out/lib/"
      for backend in tegra-udrm tegra nvidia-drm; do
        ln -s ../libnvidia-allocator.so "$out/lib/gbm/$backend"_gbm.so
      done
      cp wayland/usr/share/egl/egl_external_platform.d/*.json \
        gbm/usr/share/egl/egl_external_platform.d/*.json "$out/share/egl/egl_external_platform.d/"
      for file in "$out/share/egl/egl_external_platform.d/"*.json; do
        sed -i "s|\"libnvidia-egl-|\"$out/lib/libnvidia-egl-|g" "$file"
      done
      for name in wayland gbm; do
        cp "$name/usr/share/doc/nvidia-l4t-$name/copyright" "$out/share/licenses/nvidia-l4t-$name-copyright"
      done
      runHook postInstall
    '';
    meta = { license = lib.licenses.unfree; platforms = [ "aarch64-linux" ]; };
  };
  # The Tegra UDRM kernel module exposes the device nodes; the actual
  # modesetting operation is implemented by this corresponding userspace
  # libdrm shim. Keep it out of the normal graphics driver search path.
  nvdcDrm = pkgs.stdenvNoCC.mkDerivation {
    pname = "nano-r35-nvdc-drm";
    version = "35.6.5";
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [ pkgs.dpkg pkgs.autoPatchelfHook ];
    buildInputs = [ graphics.driver cuda11.driver ];
    appendRunpaths = [ "$ORIGIN" "${graphics.driver}/lib" "${cuda11.driver}/lib" ];
    installPhase = ''
      runHook preInstall
      dpkg-deb -x ${deb "nvidia-l4t-core"} core
      mkdir -p "$out/lib" "$out/share/licenses"
      cp core/usr/lib/aarch64-linux-gnu/tegra/libdrm.so.2 "$out/lib/"
      # The NVIDIA shim loads the real libdrm under this historical
      # filename. Nixpkgs now uses a different versioned filename.
      ln -s ${pkgs.libdrm}/lib/libdrm.so.2 "$out/lib/libdrm.so.2.4.0"
      cp core/usr/share/doc/nvidia-l4t-core/copyright "$out/share/licenses/"
      runHook postInstall
    '';
    meta = { license = lib.licenses.unfree; platforms = [ "aarch64-linux" ]; };
  };
  weston = pkgs.stdenvNoCC.mkDerivation {
    pname = "nano-r35-weston-compat";
    version = "35.6.5";
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [ pkgs.dpkg pkgs.autoPatchelfHook ];
    buildInputs = [
      pkgs.wayland pkgs.libffi_3_3 pkgs.libdrm pkgs.libgbm pkgs.libglvnd
      pkgs.libinput pkgs.libevdev pkgs.libxkbcommon pkgs.libunwind
      pkgs.pixman pkgs.cairo pkgs.libpng pkgs.libjpeg8 pkgs.zlib pkgs.systemd
      pkgs.stdenv.cc.cc.lib platforms graphics.driver cuda11.driver
    ];
    appendRunpaths = [
      "$ORIGIN" "${graphics.driver}/lib" "${cuda11.driver}/lib" "${platforms}/lib" "${pkgs.libgbm}/lib"
    ];
    installPhase = ''
      runHook preInstall
      dpkg-deb -x ${deb "nvidia-l4t-weston"} vendor
      source=vendor/usr/lib/aarch64-linux-gnu/tegra/weston
      mkdir -p "$out/bin" "$out/lib/weston" "$out/libexec/weston" "$out/share/licenses"
      cp "$source"/{weston,weston-info,weston-simple-egl,weston-simple-shm} "$out/bin/"
      cp "$source"/weston-desktop-shell "$out/libexec/weston/"
      cp "$source"/{libweston-6.so.0,libweston-desktop-6.so.0} "$out/lib/"
      cp "$source"/{drm-backend.so,wayland-backend.so,gl-renderer.so,desktop-shell.so,fullscreen-shell.so} "$out/lib/weston/"
      cp -a vendor/usr/share/weston "$out/share/"
      cp vendor/usr/share/doc/nvidia-l4t-weston/copyright "$out/share/licenses/"
      runHook postInstall
    '';
    meta = { license = lib.licenses.unfree; platforms = [ "aarch64-linux" ]; };
  };
  eglProbe = pkgs.stdenv.mkDerivation {
    pname = "nano-wayland-egl-probe";
    version = "1";
    src = ./wayland-tests;
    nativeBuildInputs = [ pkgs.wayland-scanner pkgs.pkg-config ];
    buildInputs = [ pkgs.wayland pkgs.wayland-protocols pkgs.libglvnd ];
    buildPhase = ''
      runHook preBuild
      protocol=${pkgs.wayland-protocols}/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml
      wayland-scanner client-header "$protocol" xdg-shell-client-protocol.h
      wayland-scanner private-code "$protocol" xdg-shell-protocol.c
      "$CC" -std=c11 -O2 -Wall -Wextra egl_wayland_check.c xdg-shell-protocol.c \
        $(pkg-config --cflags --libs wayland-client wayland-egl egl glesv2) -o nano-wayland-egl-probe
      runHook postBuild
    '';
    installPhase = "install -Dm755 nano-wayland-egl-probe $out/bin/nano-wayland-egl-probe";
  };
  start = pkgs.writeShellApplication {
    name = "nano-wayland-start";
    runtimeInputs = [ pkgs.systemd pkgs.coreutils pkgs.gnugrep ];
    text = ''
      if [ "$EUID" -ne 0 ]; then
        echo "Use sudo to start the isolated test compositor." >&2
        exit 1
      fi
      tr '\0' '\n' < /proc/device-tree/compatible | grep -qx nvidia,tegra210
      if [ ! -c /dev/dri/card0 ]; then
        echo "Missing Tegra UDRM device. Boot with nano.wayland.enable first." >&2
        exit 1
      fi
      if systemctl is-active --quiet display-manager.service || systemctl is-active --quiet nano-x11-local.service; then
        echo "Stop the existing graphical session before the Wayland test." >&2
        exit 1
      fi
      oldVT=$(cat /sys/class/tty/tty0/active)
      if [[ ! "$oldVT" =~ ^tty[0-9]+$ ]]; then
        echo "Cannot identify the current console VT." >&2
        exit 1
      fi
      exec systemd-run --unit=nano-wayland-local \
        --property="ExecStopPost=${pkgs.kbd}/bin/chvt ''${oldVT#tty}" \
        --property=RuntimeMaxSec=180 --property=TimeoutStopSec=15 --property=Restart=no --property=LimitCORE=0 \
        --property=RuntimeDirectory=nano-wayland-test --property=RuntimeDirectoryMode=0700 \
        --property=BindReadOnlyPaths=${weston}/lib/weston:/usr/lib/aarch64-linux-gnu/weston \
        --property=BindReadOnlyPaths=${weston}/libexec/weston:/usr/lib/weston \
        --property=BindReadOnlyPaths=${weston}/share/weston:/usr/share/weston \
        --setenv=HOME=/root --setenv=XDG_RUNTIME_DIR=/run/nano-wayland-test \
        --setenv=LD_LIBRARY_PATH=${nvdcDrm}/lib \
        --setenv=GBM_BACKENDS_PATH=${platforms}/lib/gbm \
        --setenv=__EGL_EXTERNAL_PLATFORM_CONFIG_DIRS=${platforms}/share/egl/egl_external_platform.d \
        --setenv=XKB_CONFIG_ROOT=${pkgs.xkeyboard-config}/share/X11/xkb \
        --setenv=__GL_SHADER_DISK_CACHE=0 \
        ${weston}/bin/weston --backend=drm-backend.so --use-egldevice --tty=7 \
          --socket=nano-wayland-0 --idle-time=0 --no-config
    '';
  };
  check = pkgs.writeShellApplication {
    name = "nano-wayland-check";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      if [ "$EUID" -ne 0 ]; then
        echo "Use sudo for the private root-owned test socket." >&2
        exit 1
      fi
      unset DISPLAY LD_LIBRARY_PATH __EGL_VENDOR_LIBRARY_FILENAMES __EGL_VENDOR_LIBRARY_DIRS
      export XDG_RUNTIME_DIR=/run/nano-wayland-test WAYLAND_DISPLAY=nano-wayland-0
      export __EGL_EXTERNAL_PLATFORM_CONFIG_DIRS=${platforms}/share/egl/egl_external_platform.d
      export GBM_BACKENDS_PATH=${platforms}/lib/gbm __GL_SHADER_DISK_CACHE=0
      export LD_LIBRARY_PATH=${nvdcDrm}/lib
      timeout -k 5 15 ${weston}/bin/weston-info
      exec timeout -k 5 45 ${eglProbe}/bin/nano-wayland-egl-probe
    '';
  };
  tools = pkgs.symlinkJoin {
    name = "nano-r35-wayland-tools";
    paths = [ start check weston ];
  };
in { inherit platforms nvdcDrm weston eglProbe start check tools; }
