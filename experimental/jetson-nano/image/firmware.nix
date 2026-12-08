{ pkgs, lib }:
let
  deb = name: hash: pkgs.fetchurl {
    url = "https://repo.download.nvidia.com/jetson/t210/pool/main/n/${name}/${name}_32.7.6-20241104234540_arm64.deb";
    inherit hash;
  };
  firmware = deb "nvidia-l4t-firmware" "sha256-BATX3eqO2mTEkvLE4ynB+So0bZJ+qmkm7EcjPnAGnv8=";
  xusb = deb "nvidia-l4t-xusb-firmware" "sha256-KY0aSBur3YTlrnSmRXbzJj48wIhS8/s5pHllWluV74Y=";
in pkgs.runCommand "tegra210-r32-firmware" {
  nativeBuildInputs = [ pkgs.dpkg ];
  meta.license = lib.licenses.unfree;
  passthru.compressFirmware = false;
} ''
  dpkg-deb -x ${firmware} firmware
  dpkg-deb -x ${xusb} xusb
  mkdir -p "$out/lib/firmware/nvidia/tegra210" "$out/share/licenses/tegra210"
  cp -a firmware/lib/firmware/. "$out/lib/firmware/"
  cp xusb/lib/firmware/tegra21x_xusb_firmware "$out/lib/firmware/tegra21x_xusb_firmware"
  cp xusb/lib/firmware/tegra21x_xusb_firmware "$out/lib/firmware/nvidia/tegra210/xusb.bin"
  cp firmware/usr/share/doc/nvidia-l4t-firmware/copyright "$out/share/licenses/tegra210/firmware-copyright"
  cp xusb/usr/share/doc/nvidia-l4t-xusb-firmware/copyright "$out/share/licenses/tegra210/xusb-copyright"
''
