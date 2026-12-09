# An explicitly named test configuration, not imported by the default board.
# Keep external sensors, ISP and the Argus service disabled.
{ pkgs, lib, cudaHostCC, ... }@args:
let
  cuda11 = args.nanoJetpack.cuda11 or (import ./cuda11.nix { inherit pkgs lib cudaHostCC; });
  graphics = args.nanoJetpack.graphics or (import ./graphics.nix { inherit pkgs lib cuda11; });
  video = args.nanoJetpack.video or (import ./video.nix { inherit pkgs lib cuda11 graphics; });
  camera = args.nanoJetpack.camera or (import ./camera.nix { inherit pkgs lib cuda11 graphics video; });
  nanoKernel = args.nanoKernel or (import ./prebuilt-kernel.nix { inherit pkgs lib; });
  dtbName = "tegra210-p3448-0000-p3449-0000-b00-r35.dtb";
  tpgDtb = pkgs.runCommand "nano-b01-tpg-dtbs" {
    nativeBuildInputs = [ pkgs.dtc ];
  } ''
    mkdir -p "$out"
    dtc -@ -I dts -O dtb -o overlay.dtbo ${./camera-tests/tegra210-tpg.dtso}
    fdtoverlay -i ${nanoKernel}/dtbs/${dtbName} -o "$out/${dtbName}" overlay.dtbo
    test "$(fdtget "$out/${dtbName}" /host1x/vi status)" = okay
    test "$(fdtget "$out/${dtbName}" /tegra-camera-platform status)" = okay
    test "$(fdtget -t x "$out/${dtbName}" /external-memory-controller@7001b000 phandle)" = 21
    for path in /cam_i2cmux /host1x/isp@54600000 /host1x/isp@54680000; do
      test "$(fdtget "$out/${dtbName}" "$path" status)" = disabled
    done
  '';
  tpgModule = pkgs.runCommand "nano-t210-tpg-module" {
    src = args.tpgBundle or ./tpg-bundle;
    meta.license = lib.licenses.gpl2Only;
  } ''
    (cd "$src" && sha256sum --quiet -c SHA256SUMS)
    mkdir -p "$out/lib/modules/5.10.216-tegra/extra"
    cp "$src/nvhost-vi-tpg-t210.ko" "$out/lib/modules/5.10.216-tegra/extra/"
  '';
  tpgCheck = pkgs.writeShellApplication {
    name = "nano-tpg-check";
    runtimeInputs = [ pkgs.v4l-utils pkgs.coreutils pkgs.gnugrep pkgs.gnused pkgs.python3 ];
    text = ''
      export NANO_TPG_MODULE="${tpgModule}/lib/modules/5.10.216-tegra/extra/nvhost-vi-tpg-t210.ko"
      exec ${pkgs.bash}/bin/bash ${./camera-tests/tpg_check.sh} "$@"
    '';
  };
in {
  hardware.deviceTree.dtbSource = lib.mkForce tpgDtb;
  environment.systemPackages = [ camera.launcher camera.check pkgs.v4l-utils tpgCheck ];
  # No automatic module loading; require explicit checks of the platform first.
  services.udev.extraRules = ''
    ACTION=="add|change", SUBSYSTEM=="video4linux", ATTR{name}=="*tpg*", GROUP="video", MODE="0660"
  '';
}
