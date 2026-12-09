{ pkgs, lib, cuda11, graphics, display }:
let
  sources = builtins.fromJSON (builtins.readFile ./desktop-sources.json);
  inputDeb = pkgs.fetchurl { inherit (sources."xserver-xorg-input-libinput") url sha256; };
  inputDriver = pkgs.stdenvNoCC.mkDerivation {
    pname = "nano-xorg-input-libinput-abi24";
    version = "0.29.0-1";
    dontUnpack = true;
    dontStrip = true;
    nativeBuildInputs = [ pkgs.dpkg pkgs.autoPatchelfHook pkgs.python3 pkgs.python3.pkgs.pyelftools ];
    buildInputs = [ pkgs.libinput ];
    installPhase = ''
      dpkg-deb -x ${inputDeb} driver
      mkdir -p "$out/lib/xorg/modules/input" "$out/share/X11/xorg.conf.d" "$out/share/licenses"
      cp driver/usr/lib/xorg/modules/input/libinput_drv.so "$out/lib/xorg/modules/input/"
      cp driver/usr/share/X11/xorg.conf.d/40-libinput.conf "$out/share/X11/xorg.conf.d/"
      cp driver/usr/share/doc/xserver-xorg-input-libinput/copyright "$out/share/licenses/"
    '';
    meta = { license = lib.licenses.mit; platforms = [ "aarch64-linux" ]; };
  };
  # Keep the display probe and all of the validated GPU libraries untouched.
  # A separate module tree is required because Xorg loads drivers by ABI.
  modules = pkgs.symlinkJoin {
    name = "nano-r35-xorg-desktop-modules";
    paths = [ display.server inputDriver ];
  };
  xorgInner = pkgs.writeShellApplication {
    name = "nano-xorg-desktop-inner";
    runtimeInputs = [ pkgs.util-linux pkgs.coreutils ];
    text = ''
      # The caller creates a private mount namespace for Xorg only. LightDM
      # and applications must *not* inherit the temporary /usr/bin view.
      if [ "$(readlink /proc/self/ns/mnt)" = "$(readlink /proc/1/ns/mnt)" ]; then
        echo "Refusing to modify the host mount namespace." >&2
        exit 1
      fi
      mount --bind ${pkgs.xkbcomp}/bin /usr/bin
      mount -o remount,bind,ro /usr/bin
      export LD_LIBRARY_PATH="${graphics.driver}/lib:${cuda11.driver}/lib"
      exec ${display.server}/bin/Xorg \
        -modulepath ${modules}/lib/xorg/modules \
        -config ${./desktop-tests/xorg-desktop.conf} \
        -configdir ${inputDriver}/share/X11/xorg.conf.d \
        -xkbdir ${pkgs.xkeyboard-config}/share/X11/xkb -fp built-ins "$@" -nolisten tcp
    '';
  };
  launcher = pkgs.writeShellApplication {
    name = "nano-xorg-desktop";
    runtimeInputs = [ pkgs.util-linux pkgs.coreutils pkgs.gnugrep ];
    text = ''
      # LightDM may query the executable version separately.
      if [ "$#" -eq 1 ] && [ "$1" = "-version" ]; then
        exec ${display.server}/bin/Xorg -version
      fi
      if [ "$EUID" -ne 0 ]; then
        echo "The Tegra210 display server must be started by the local display manager." >&2
        exit 1
      fi
      tr '\0' '\n' < /proc/device-tree/compatible | grep -qx nvidia,tegra210
      # Accept LightDM's generated authorization file; never disable access
      # control or network isolation, and do not bypass the input/DRI ABI.
      authFile=
      nextAuth=0
      for arg in "$@"; do
        if [ "$arg" = "-ac" ] || [ "$arg" = "-listen" ]; then echo "Local authenticated X11 only." >&2; exit 1; fi
        if [ "$nextAuth" = 1 ]; then authFile="$arg"; nextAuth=0; continue; fi
        if [ "$arg" = "-auth" ]; then nextAuth=1; fi
      done
      if [ -z "$authFile" ] || [ ! -f "$authFile" ]; then
        echo "Display manager did not provide Xauthority." >&2
        exit 1
      fi
      exec unshare --mount --propagation private ${xorgInner}/bin/nano-xorg-desktop-inner "$@"
    '';
  };
  check = pkgs.writeShellApplication {
    name = "nano-desktop-check";
    runtimeInputs = [ pkgs.coreutils pkgs.gnugrep pkgs.procps pkgs.xrandr pkgs.xinput pkgs.xprop ];
    text = ''
      if [ -z "''${DISPLAY:-}" ] || [ -z "''${XAUTHORITY:-}" ]; then
        echo "Run as the logged-in desktop user, not as root." >&2
        exit 1
      fi
      if [ "$EUID" -eq 0 ]; then exit 1; fi
      for cmd in xfce4-session xfwm4 xfce4-panel xfdesktop; do
        # Nix wraps GTK executables. Linux comm is truncated, and a wrapped
        # program may set argv[0] to just its basename. Inspect the actual
        # executable of processes belonging to this user instead.
        found=0
        while IFS= read -r pid; do
          exe=$(readlink "/proc/$pid/exe" 2>/dev/null || true)
          case "$exe" in
            /nix/store/*/bin/"$cmd"|/nix/store/*/bin/."$cmd"-wrapped) found=1; break ;;
          esac
        done < <(pgrep -u "$UID" .)
        if [ "$found" -ne 1 ]; then
          echo "Missing desktop process: $cmd" >&2
          exit 1
        fi
        echo "DESKTOP_PROCESS=$cmd"
      done
      xrandr --query
      # List only device names and IDs: do not record typed or pointer input.
      xinput list
      xprop -root _NET_SUPPORTING_WM_CHECK | grep -E 'window id # 0x[1-9a-fA-F][0-9a-fA-F]*'
      echo XFCE_SESSION_CHECK=PASS
    '';
  };
  powerStatus = pkgs.writeShellApplication {
    name = "nano-power-status";
    runtimeInputs = [ pkgs.systemd pkgs.coreutils pkgs.gnugrep ];
    text = ''
      if [ "$EUID" -ne 0 ]; then
        echo "Run with sudo to read the kernel journal; no settings are changed." >&2
        exit 1
      fi
      bootLog=$(journalctl -k -b --no-pager -o short-monotonic)
      recentLog=$(journalctl -k -b --since "2 minutes ago" --no-pager -o short-monotonic)
      total=$(printf '%s\n' "$bootLog" | grep -c 'soctherm: OC ALARM' || true)
      recent=$(printf '%s\n' "$recentLog" | grep -c 'soctherm: OC ALARM' || true)
      echo "OC_ALARMS_THIS_BOOT=$total"
      echo "OC_ALARMS_LAST_2_MINUTES=$recent"
      printf '%s\n' "$bootLog" | grep 'soctherm: OC ALARM' | tail -5 || true
      for zone in /sys/class/thermal/thermal_zone*; do
        if [ -r "$zone/type" ] && [ -r "$zone/temp" ]; then
          printf 'THERMAL_MILLIC %s %s\n' "$(cat "$zone/type")" "$(cat "$zone/temp")"
        fi
      done
      echo "Zero recent alarms does not establish adequate power delivery."
      if [ "$recent" -gt 0 ]; then
        echo "Recent electrical protection event: stop load and check power supply." >&2
        exit 3
      fi
    '';
  };
in { inherit inputDriver modules launcher check powerStatus; }
