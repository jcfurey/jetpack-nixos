# Jetson Nano B01 kernel bundle

This independent x86_64-linux flake produces the ARM64 Linux 5.10.216-tegra kernel, matching in-tree modules, and two B01 device-tree variants. It is the kernel build input to the adjacent NixOS image flake, not a complete standard NixOS kernel development package.

## Pinned sources

- R35.6.0 NVIDIA kernel: [OE4T/linux-tegra-5.10](https://github.com/OE4T/linux-tegra-5.10/tree/4bce4d148ef3ff159ab55c127d8761aeaac5cc28).
- R32.7.6 device-tree base: [OE4T/linux-tegra-4.9](https://github.com/OE4T/linux-tegra-4.9/tree/6944a5ce1dae5947ff24ada6b6592d9e3062d38c).
- Community port: [igsova/jetson-nano-ubuntu-26](https://github.com/igsova/jetson-nano-ubuntu-26/tree/e51e51d46539201fbbadadf9a18317914ddd0081), including its 27-patch GPL-2.0-only series, kernel fragment and DTBs. The Nix build recipe adapts the project's MIT host script; see `LICENSE.reference`.
- Nixpkgs: `714a5f8c4ead6b31148d829288440ed033ccc041`.

## Build

From this directory on an x86_64 Nix machine:

```sh
nix flake check --no-build
nix build .#kernel -L
(cd result && sha256sum -c SHA256SUMS)
```

The bundle contains `Image`, `lib/modules/5.10.216-tegra/`, `dtb/`, `config`, `System.map` and `SHA256SUMS`. The default DTB is `tegra210-p3448-0000-p3449-0000-b00-r35.dtb`; the alternate `-r35-gpu-smmu.dtb` is also built, but is not the boot default.

A fallback using a locally installed GCC 13 toolchain (native and aarch64-linux-gnu cross compiler) is provided:

```sh
./host-build.sh /path/to/locked-r35-source /path/to/locked-r32-source /path/to/locked-reference/patches/jp5 /path/to/new-work-directory
```

Use source archives/trees at the exact locked revisions, not a Git worktree for the kernel source. The script works in a new directory and refuses to overwrite an existing one. The freshly produced `kernel-output/` is the bundle to use in the image flake. It requires typical kernel build dependencies (make, GCC, target binutils, git, bc, bison, flex, perl, python3, kmod, pkg-config, OpenSSL and development libraries).

## Validation and limitations

The flake evaluated successfully; the actual kernel was cross-built with the shared recipe and Ubuntu GCC 13.4.0/binutils 2.46 via the fallback. All 27 patches applied, both DTBs compiled, all 1,101 modules were built and checksummed, and the resulting primary kernel/DTB booted NixOS on the original B01 Nano. A full source-based Nix derivation build was not performed on the development host. Bit-for-bit build reproducibility has not been demonstrated, particularly regarding generated kernel-signing metadata.

The bundle is verified for board compatibility, EMC phandle, ARM64 image header, exact kernel release and required GPU/network modules. The image flake repackages it for NixOS; external kernel-module development and a conventional source-built `linuxPackagesFor` integration remain follow-on work. No firmware flashing is performed.
