# Jetson Nano B01 kernel bundle

The root JetPack NixOS flake builds this pinned ARM64 Linux 5.10.216-tegra kernel recipe by default for the original Nano. It produces the checked kernel bundle (in-tree modules and two B01 DTBs) and a separate matching sensorless TPG output. The independent port flake remains available with the same source pins and build recipe. This is not yet a complete standard NixOS external-module development package.

## Pinned sources

- R35.6.0 NVIDIA kernel: [OE4T/linux-tegra-5.10](https://github.com/OE4T/linux-tegra-5.10/tree/4bce4d148ef3ff159ab55c127d8761aeaac5cc28).
- R32.7.6 device-tree base: [OE4T/linux-tegra-4.9](https://github.com/OE4T/linux-tegra-4.9/tree/6944a5ce1dae5947ff24ada6b6592d9e3062d38c).
- Community port: [igsova/jetson-nano-ubuntu-26](https://github.com/igsova/jetson-nano-ubuntu-26/tree/e51e51d46539201fbbadadf9a18317914ddd0081), including its 27-patch GPL-2.0-only series, kernel fragment and DTBs. The Nix build recipe adapts the project's MIT host script; see `LICENSE.reference`.
- Nixpkgs: `714a5f8c4ead6b31148d829288440ed033ccc041`.

## Build

From the repository root on an x86_64 Nix machine, the main flake provides a native cross-kernel build:

```sh
nix build .#nano-kernel -L
(cd result && sha256sum -c SHA256SUMS)
nix build .#nano-tpg-module -L -o result-tpg
(cd result-tpg && sha256sum -c SHA256SUMS)
```

The independent port flake also exposes `kernel` and `tpg` on x86_64-linux and aarch64-linux. The main module selects the build platform with `nano.kernelBuildPlatform` (default native), and an explicit `nano.kernelBundle` remains supported. The source-built optional TPG is compiled in the same prepared Kbuild tree, not copied from an older build.

The bundle contains `Image`, `lib/modules/5.10.216-tegra/`, `dtb/`, `config`, `System.map` and `SHA256SUMS`. The default DTB is `tegra210-p3448-0000-p3449-0000-b00-r35.dtb`; the alternate `-r35-gpu-smmu.dtb` is also built, but is not the boot default.

A fallback using a locally installed GCC 13 toolchain (native and aarch64-linux-gnu cross compiler) is provided:

```sh
./host-build.sh /path/to/locked-r35-source /path/to/locked-r32-source /path/to/locked-reference/patches/jp5 /path/to/new-work-directory
```

Use source archives/trees at the exact locked revisions, not a Git worktree for the kernel source. The script works in a new directory and refuses to overwrite an existing one. The freshly produced `kernel-output/` is the bundle to use in the image flake. It requires typical kernel build dependencies (make, GCC, target binutils, git, bc, bison, flex, perl, python3, kmod, pkg-config, OpenSSL and development libraries).

## Validation and limitations

The original fallback cross-build with Ubuntu GCC 13.4.0/binutils 2.46 booted on the B01 hardware. The root flake's actual Nix source build now also succeeds using a Nix-built GCC 13.4.0 ARM64 cross compiler and binutils 2.46. Fresh fixed-output fetches of all three pinned source archives matched their lock hashes. All 27 patches applied, the reference config checks passed, and the 1,101 in-tree ARM64 modules and separately built T210 TPG were checksummed.

The new kernel Image has the same size, header flags and load geometry as the old Image. Both DTBs have identical decompiled properties except the informational `nvidia,dtbbuildtime` metadata; EMC phandle remains 0x21. Config differences are toolchain auto-detection only, with all actual GCC plugin options disabled as before. Module path lists are identical and signatures on every in-tree module verify against the public certificate embedded in the actual Image. To repeat that check, use Python 3, OpenSSL and coreutils:

```sh
python3 experimental/jetson-nano/port/verify-kernel-signatures.py result
```

The new optional TPG is built against the same prepared Kbuild and symbols and is never loaded in the base configuration. Native ARM64 source evaluation passes; the full source build was performed on x86_64. The resulting source-built kernel rebooted successfully on the actual B01 as generation 12 and passed the full baseline hardware regression; see [validation](../validation.md#source-built-generation-12-boot-acceptance--2026-12-09). Bit-for-bit build reproducibility has not been established, because the kernel retains its generated build-time signing key/metadata. The main module uses the resulting checked source-build dependency through its existing `linuxPackagesFor` adapter; the matching Kbuild development SDK is described below. No firmware flashing is performed.

## External kernel modules

The source kernel produces a separate `abi` output containing its exact
`.config`, `Module.symvers`, generated target headers and module linker
script. It includes a SHA256 manifest and the kernel Image hash, not the
kernel's private signing key or build-host executables. A separate SDK
derivation applies the same pinned patches, prepares Kbuild tools for the
**module build machine**, checks compatible configuration, and restores
that exact target ABI snapshot. It retains the kernel and NVIDIA headers,
Kbuild metadata and scripts, rather than a full kernel debug/build tree.

From the repository root on x86_64:

```sh
nix build .#nano-kernel-abi -o result-abi
nix build .#nano-kernel-dev -o result-sdk
```

This SDK has x86_64 host helpers and ARM64 target headers for cross-compiling
modules. The ARM64 flake package of the same name instead selects the native
source kernel and ARM64 host tools. If the NixOS configuration selects an
x86_64 kernel build, **build the configuration's `kernel.dev`** to obtain
the matching ARM64 SDK, not the standalone native-kernel package:

```sh
nix build .#nixosConfigurations.nano.config.boot.kernelPackages.kernel.dev
```

The source-built kernel adapter provides the normal NixOS
`boot.kernelPackages.callPackage`, `kernelModuleMakeFlags` and
`kernel.moduleBuildDependencies` interface, using GCC 13. For example, in
a configuration module (where `jetpack` is your flake input):

```nix
{ config, ... }: {
  boot.extraModulePackages = [
    (config.boot.kernelPackages.callPackage
      (jetpack.outPath + "/pkgs/tegra210/sdk-smoke") { })
  ];
}
```

The [example](../../../pkgs/tegra210/sdk-smoke/default.nix) is an inert GPL
module with a read-only marker; it is not automatically loaded. Ordinary
headless, desktop and camera configurations do not depend on the development
SDK closure. An explicit legacy kernel-bundle override still has only
the earlier config placeholder, not a prepared SDK.

The in-tree modules remain signed and symbol-versioned. No private signing
key is exported. Unsigned external modules may taint the running kernel
under its existing module signature policy; an enforcing policy would
require a separately trusted signing key. The SDK does not change the
signature policy or claim arbitrary third-party module compatibility.
