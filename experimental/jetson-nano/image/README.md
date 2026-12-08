# P3450 B01 headless NixOS image and compute packages

This flake packages the tested kernel bundle, NVIDIA R32.7.6 firmware, compute-only R35.6.5 driver, CUDA 11.4 development toolkit, cuBLAS 11.6.6.84, cuDNN 8.6.0.166 and TensorRT 8.5.2. It was built with Nixpkgs revision `714a5f8c4ead6b31148d829288440ed033ccc041`; nvcc uses GCC 11.5 from historical Nixpkgs `50ab793786d9de88ee30ec4e4c24fb4236fc2674` rewrapped with the current libc and binutils.

## Local input preparation

The checked-in configuration deliberately expects **three local, ignored inputs**, so no public image contains a shared password or a specific developer's authorized key:

1. `kernel-bundle/` — built via the [kernel flake](../port/README.md); copy the complete output directory (including its SHA256SUMS) here.
2. `nano-port.pub` — your own SSH public key (never a private key).
3. `console-password.hash` — a fresh password hash for the local `jetson` account and sudo, generated for your device. Use a high-entropy unique password. This is a NixOS initial password hash and will be included in the system closure; do not use a reused password or distribute a configured rootfs publicly.

For example, from this directory after building the adjacent kernel flake:

```sh
test ! -e kernel-bundle
cp -a "$(readlink -f ../port/result)" kernel-bundle
(cd kernel-bundle && sha256sum -c SHA256SUMS)
install -m 0600 ~/.ssh/id_ed25519.pub nano-port.pub
# mkpasswd (from whois on Debian-family hosts) prompts for the password.
(umask 077; mkpasswd -m yescrypt > console-password.hash)
```

Use an absolute **path: flake URL** when building the system so the three intentionally untracked local inputs are included in the flake snapshot. The kernel and packages can be built separately; only the rootfs/system requires these local inputs. Do not force-add them to Git.

## Build on x86_64 host

Configure Nix to build aarch64-linux derivations using native ARM64 build capacity or ARM64 user-mode emulation. The filesystem assembly derivation is x86_64-linux; the NixOS system closure is aarch64-linux. The initial development system was built in an isolated host Nix builder using temporary QEMU ARM64 emulation. No non-Nix Debian maintainer scripts are run.

```sh
nix build "path:$PWD#packages.aarch64-linux.rootfs" -L -o result-rootfs
nix build "path:$PWD#nixosConfigurations.nano-b01.config.system.build.toplevel" -L -o result-system
```

The rootfs is a regular ext4 filesystem image with the legacy feature flags supported by stock Nano U-Boot. The original R32.7.6 boot partitions are separate. The initrd loads the needed board/XUSB firmware; the configuration uses generic extlinux, absolute boot paths, the tested APP partition GUID, and a safe legacy iptables backend rather than nftables (NF_TABLES is absent from the reference kernel). SSH is key-only, root SSH and SSH password auth are disabled. The USB ECM gadget uses `192.168.55.1/24` and DHCP bound to the USB interface without a default route or DNS.

## Assemble a regular SD image

The known-good template is the B01 reference release [nano26-2026.12](https://github.com/igsova/jetson-nano-ubuntu-26/releases/tag/nano26-2026.12), asset `nano26-2026.12.img.xz`. Its tested compressed SHA-256 is:

```
14ccafbca2a621aa3638c3794bcc79e02981061b6794b4ffa33aa9cbe3ca47a8
```

Obtain the template and verify its checksum and license before use; decompress it to a regular image file. This procedure reuses only the 13 stock NVIDIA boot partitions, not the Ubuntu APP filesystem. Install `sfdisk`, `sgdisk`, `e2fsprogs`, Python 3 and GNU coreutils on the assembly host.

```sh
python3 assemble-image.py nano26-2026.12.img "$(readlink -f result-rootfs)" nano-b01-nixos.img
```

An optional final argument specifies the exact target card capacity in bytes so APP can span the full device. The assembler is deliberately restricted to regular files and refuses existing output or block device paths. It validates GPT layout, ext4 features, extlinux, boot partitions and rootfs bytes. The original successful initial boot used a separately validated 58 GiB microSD with stock firmware already on the Nano. The base image was written only to an explicitly confirmed spare card. **The current inference-enabled system was deployed and reboot-tested as a NixOS generation; a newly assembled all-in-one inference rootfs has not been flashed/tested from scratch.** Carefully verify hardware, firmware and the target card before doing any write.

## Installed tests

Run these on the actual Nano as the ordinary `jetson` user:

```sh
nano-cuda11-check
nano-cuda11-compile-check
nano-cuda11-check --nvrtc "$CUDA_PATH/lib/libnvrtc.so.11.2"
nano-cuda11-libs-check
nano-inference-dev-check
nano-tensorrt-check
```

The flake also exports packages `cuda11-driver`, `cuda11-toolkit`, `cublas`, `cudnn`, `tensorrt` and each check. The `cuda11` development shell supplies CUDA and inference library roots. The installed system exposes `CUDA_PATH`, `CUDA_HOME`, `CUBLAS_ROOT`, `CUDNN_ROOT`, and `TENSORRT_ROOT`, without imposing a global LD_LIBRARY_PATH.

## NVIDIA packaging

The SHA-256-pinned input manifests source the official NVIDIA R35.6.5 JetPack 5 ARM64 driver and toolkit and CUDA 11.4 library debs, while `firmware.nix` fetches original R32.7.6 firmware. Nix extracts data, retains the vendor copyright notices and patches load paths, resolving required ELF dependencies. The TensorRT development package includes official cuDLA linkage dependencies; the original Nano has no DLA accelerator. Development headers and shared libraries are included, not static archives. The system only provides the compute portion of the driver (not a desktop graphics stack).

The TensorRT tests use a deterministic synthetic ONNX network and reference outputs from the MIT-licensed reference project (license notices in the test directories). The C++ SDK and CLI are currently validated; TensorRT Python bindings, modern Python ML wheels, other CUDA SDK math libraries, CUDA 12, accelerated graphics, media and camera remain future work.
