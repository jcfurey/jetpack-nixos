{ pkgs, lib, cuda11, graphics }:
let
  sources = builtins.fromJSON (builtins.readFile ./display-sources.json)
    // builtins.fromJSON (builtins.readFile ./cuda11-sources.json);
  deb = name: pkgs.fetchurl { inherit (sources.${name}) url sha256; };
  server = pkgs.stdenvNoCC.mkDerivation {
    pname = "nano-r35-xorg-compat";
    version = "1.20.13-20.04.20";
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [ pkgs.dpkg pkgs.autoPatchelfHook pkgs.python3 pkgs.python3.pkgs.pyelftools ];
    buildInputs = [
      pkgs.dbus pkgs.systemd pkgs.libselinux pkgs.libgcrypt pkgs.libunwind
      pkgs.libpciaccess pkgs.libdrm pkgs.pixman pkgs.libxfont_2
      pkgs.libxau pkgs.libxshmfence pkgs.libxdmcp pkgs.audit pkgs.libbsd
      pkgs.libglvnd pkgs.stdenv.cc.cc.lib pkgs.libx11 pkgs.libxext
      graphics.driver cuda11.driver
    ];
    appendRunpaths = [ "$ORIGIN" "${graphics.driver}/lib" "${cuda11.driver}/lib" ];
    installPhase = ''
      runHook preInstall
      dpkg-deb -x ${deb "xserver-xorg-core"} xorg
      dpkg-deb -x ${deb "nvidia-l4t-3d-core"} nvidia
      mkdir -p "$out/bin" "$out/lib/xorg/modules/extensions" "$out/lib/xorg/modules/drivers" "$out/share/licenses" "$out/share/empty-conf"
      cp xorg/usr/lib/xorg/Xorg "$out/bin/"
      cp xorg/usr/lib/xorg/modules/{libfb.so,libwfb.so} "$out/lib/xorg/modules/"
      cp xorg/usr/lib/xorg/modules/extensions/libglx.so "$out/lib/xorg/modules/extensions/"
      cp nvidia/usr/lib/xorg/modules/drivers/nvidia_drv.so "$out/lib/xorg/modules/drivers/"
      cp nvidia/usr/lib/xorg/modules/extensions/libglxserver_nvidia.so "$out/lib/xorg/modules/extensions/"
      cp xorg/usr/share/doc/xserver-xorg-core/copyright "$out/share/licenses/xserver-xorg-core-copyright"
      cp nvidia/usr/share/doc/nvidia-l4t-3d-core/copyright "$out/share/licenses/nvidia-l4t-3d-core-copyright"
      cp nvidia/usr/share/doc/nvidia-tegra/LICENSE.libGLX_nvidia-libglxserver_nvidia "$out/share/licenses/"
      runHook postInstall
    '';
    meta = {
      description = "Experimental ABI-compatible Xorg for the R35 Tegra210 DDX (not a general desktop server)";
      license = lib.licenses.unfree;
      platforms = [ "aarch64-linux" ];
    };
  };
  launcher = pkgs.writeShellApplication {
    name = "nano-xorg-r35";
    runtimeInputs = [ pkgs.coreutils pkgs.gnugrep ];
    text = ''
      if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
        echo "Usage: nano-xorg-r35 XAUTHORITY LOGFILE [headless|physical] (local :1, vt7)" >&2
        exit 2
      fi
      if [ "$EUID" -ne 0 ] || [ ! -f "$1" ]; then
        echo "Run via a bounded root service with a private Xauthority file." >&2
        exit 1
      fi
      tr '\0' '\n' < /proc/device-tree/compatible | grep -qx nvidia,tegra210
      # All driver search paths are local to this isolated server process.
      export LD_LIBRARY_PATH="${graphics.driver}/lib:${cuda11.driver}/lib"
      # The compatibility binary hardcodes /usr/bin/xkbcomp. The start
      # wrapper provides it in a service-local read-only mount namespace.
      if [ ! -x /usr/bin/xkbcomp ]; then
        echo "Use nano-x11-start to provide the isolated XKB path." >&2
        exit 1
      fi
      vtArgs=()
      case "''${3:-headless}" in
        headless) cfg=${./display-tests/xorg-test.conf}; vtArgs=(-novtswitch) ;;
        physical) cfg=${./display-tests/xorg-physical.conf} ;;
        *) echo "Unknown display mode" >&2; exit 2 ;;
      esac
      exec ${server}/bin/Xorg :1 vt7 -nolisten tcp -noreset "''${vtArgs[@]}" \
        -auth "$1" -logfile "$2" -modulepath ${server}/lib/xorg/modules \
        -config "$cfg" -configdir ${server}/share/empty-conf \
        -xkbdir ${pkgs.xkeyboard-config}/share/X11/xkb -fp built-ins
    '';
  };
  start = pkgs.writeShellApplication {
    name = "nano-x11-start";
    runtimeInputs = [ pkgs.systemd ];
    text = ''
      if [ "$EUID" -ne 0 ] || [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
        echo "Usage: sudo nano-x11-start XAUTHORITY LOGFILE [headless|physical]" >&2
        exit 2
      fi
      exec systemd-run --unit=nano-x11-local --property=RuntimeMaxSec=180 \
        --property=TimeoutStopSec=15 --property=Restart=no --property=LimitCORE=0 \
        --property=BindReadOnlyPaths=${pkgs.xkbcomp}/bin:/usr/bin --setenv=HOME=/root \
        ${launcher}/bin/nano-xorg-r35 "$@"
    '';
  };
  glxProbe = pkgs.stdenv.mkDerivation {
    pname = "nano-glx-window-probe";
    version = "1";
    dontUnpack = true;
    buildInputs = [ pkgs.libx11 pkgs.libglvnd ];
    buildPhase = ''
      $CC -O2 -Wall -Wextra ${./display-tests/glx_probe.c} -o nano-glx-window-probe -lX11 -lGL
    '';
    installPhase = "install -Dm755 nano-glx-window-probe $out/bin/nano-glx-window-probe";
  };
  eglProbe = pkgs.stdenv.mkDerivation {
    pname = "nano-egl-x11-probe";
    version = "1";
    dontUnpack = true;
    buildInputs = [ pkgs.libx11 pkgs.libglvnd ];
    buildPhase = ''
      $CC -O2 -Wall -Wextra ${./display-tests/egl_x11_probe.c} -o nano-egl-x11-probe -lX11 -lEGL -lGLESv2
    '';
    installPhase = "install -Dm755 nano-egl-x11-probe $out/bin/nano-egl-x11-probe";
  };
  check = pkgs.writeShellApplication {
    name = "nano-x11-check";
    runtimeInputs = [ pkgs.coreutils pkgs.xauth pkgs.xrandr pkgs.xdpyinfo glxProbe eglProbe pkgs.vulkan-tools ];
    text = ''
      if [ -z "''${DISPLAY:-}" ] || [ -z "''${XAUTHORITY:-}" ]; then
        echo "Set the local DISPLAY and private XAUTHORITY for the running test X server." >&2
        exit 2
      fi
      unset LD_LIBRARY_PATH __GLX_VENDOR_LIBRARY_NAME LIBGL_ALWAYS_SOFTWARE
      export NANO_GRAPHICS_ROOT=${graphics.driver}
      export __GL_SHADER_DISK_CACHE=0
      timeout -k 5 15 xrandr --query
      case "''${1:-all}" in
        physical)
          xrandr --query | grep -E '^HDMI-0 connected'
          export NANO_DISPLAY_FULLSCREEN=1 NANO_DISPLAY_HOLD_SEC=25
          exec timeout -k 5 60 nano-glx-window-probe
          ;;
        glx) exec timeout -k 5 60 nano-glx-window-probe ;;
        egl) exec timeout -k 5 60 nano-egl-x11-probe ;;
        vulkan) exec timeout -k 5 60 vkcube --wsi xlib --c 60 --width 320 --height 240 --present_mode 2 ;;
        all)
          timeout -k 5 60 nano-glx-window-probe
          timeout -k 5 60 nano-egl-x11-probe
          ;;
        *) echo "Usage: nano-x11-check [all|glx|egl|vulkan|physical]" >&2; exit 2 ;;
      esac
    '';
  };
  tools = pkgs.symlinkJoin {
    name = "nano-r35-display-tools";
    paths = [ launcher start check pkgs.xauth pkgs.xkbcomp pkgs.xrandr pkgs.xdpyinfo ];
  };
in { inherit server launcher start check tools glxProbe eglProbe; }
