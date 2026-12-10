# Synthetic regular files only; no board, credentials or proprietary bytes.
{ pkgs }:
let
  fixture = pkgs.runCommand "nano-image-fixture-system" { } ''
    mkdir -p "$out/dtbs"
    echo fixture-kernel > "$out/kernel"
    echo fixture-initrd > "$out/initrd"
    echo fixture-dtb > "$out/dtbs/tegra210-p3448-0000-p3449-0000-b00-r35.dtb"
    echo fixture-init > "$out/init"
  '';
in pkgs.runCommand "nano-image-assembly-test" {
  nativeBuildInputs = with pkgs; [ python3 util-linux gptfdisk e2fsprogs.bin ];
} ''
  export NANO_FIXTURE_SYSTEM=${fixture}
  export NANO_ASSEMBLER=${../experimental/jetson-nano/image/assemble-image.py}
  bash ${./nano-image-assembly.sh}
  touch "$out"
''
