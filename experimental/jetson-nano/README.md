# Experimental Jetson Nano P3450 B01 port

This is the experimental port for the **original Jetson Nano 4 GB developer kit** (P3450, module P3448-0000, carrier P3449 B01 with two CSI connectors, Tegra210 / Maxwell SM 5.3). It is not the Orin Nano, and it is not supported by NVIDIA's official JetPack 5 BSP. The fork now selects a dedicated Tegra210 backend through the main NixOS module without changing the existing Xavier, Orin or Thor package sets. The standalone image flake remains as a fallback.

The port pairs the reference project's patched R35.6.0 downstream Linux 5.10.216 kernel and R35.6.5 compute userspace with the existing R32.7.6 (JetPack 4.6.6) boot firmware and board firmware. NixOS 26.05 is pinned independently of the legacy GCC 11 toolchain needed by CUDA 11.4.

## Status

Validated on physical P3450 B01 hardware, including a full reboot of the installed generation:

| Milestone | Status |
|---|---|
| Cross-built kernel, modules and B01 device tree | PASS (Nix source build also passes static checks) |
| Headless NixOS, extlinux, USB ECM networking and SSH | PASS |
| CUDA 11.4 driver and runtime, NVRTC and native nvcc | PASS |
| cuBLAS 11.6.6, cuDNN 8.6 and C++ inference SDK | PASS |
| TensorRT 8.5.2 ONNX engine build, inference and serialized engine reload | PASS |
| Headless EGL 1.5, OpenGL ES 3.2, OpenGL 4.6, Vulkan 1.3 compute and rendering | PASS |
| R35.6.5 VIC, NVDEC, NVENC H.264/H.265 and JPEG decode | PASS (H.264 uses compatible preset) |
| Sensorless CSI/VI (internal T210 test-pattern generator) | PASS in optional test configuration (1080p RGB32, low latency) |
| R35 Argus provider / no-sensor enumeration | PASS in optional test configuration; capture pending |
| Native X11 GLX/EGL windows and Vulkan Xlib swapchain | PASS (isolated ABI-compatible Xorg; headless) |
| Connected HDMI mode setting, X11 presentation at 1080p60 | PASS (EDID, active hardware mode and window readback) |
| Optional Xfce/LightDM desktop and ABI-compatible input | Hardware Xfce session (SSH-authenticated) and HDMI greeter PASS; physical user login/USB input pending |
| HDMI DPMS blank/wake | PASS (short greeter cycle) |
| Native Wayland (vendor Weston / EGLDevice) | PASS; separate opt-in boot generation, HDMI 1080p60, NVIDIA EGL pixel readback and frame callback |
| Physical CSI sensors / Bayer / ISP | Not yet validated |
| Main jetpack-nixos module/backend selection | Integrated and boot-tested; headless hardware regression PASS; optional variants built/staged |
| Automatic source-built kernel and matching T210 TPG | PASS; source-built generations 12–14 booted, 1,101 signatures verified, matching TPG staged |
| Source-built Kbuild SDK and external kernel modules | PASS; x86_64 and ARM64 SDK builds, matching AArch64 module CRCs, normal on-board load/unload in generation 13 |
| Standard Nixpkgs CUDA 11.4 packages | PASS; unmodified Nixpkgs SAXPY and PyCUDA, CMake math and NVRTC tests on hardware (opt-in package-set-wide CUDA) |
| Optional OpenCV 4.13.0 numeric CUDA subset | PASS; CMake consumer, GPU matrix addition and multiplication |
| Optional ONNX Runtime 1.12.1 CUDA provider | PASS; source-built legacy C++ library and single-node Add test with GPU execution-provider profile |
| Optional Python 3.12 framework bindings | PASS; cv2 CUDA Add/GEMM and ONNX Runtime CUDA Add/profile in the same Python interpreter |
| Complete private installer image | PASS offline and on hardware; exact-capacity full profile booted directly from freshly written SD card |
| Consolidated hardware acceptance | PASS; all 17 checks on both the existing installation and fresh generation 1, plus pre/post system health |

Electrical protection alarms were observed with host-USB power. After switching to regulated 5 V barrel power, the desktop closure transfer, activation, HDMI greeter and short DPMS cycle recorded no OC alarms. This is not a sustained load guarantee. The source-built integrated main-module baseline and optional DRM bridge were boot-tested through generations 12–16, with the corrected, manually started Wayland tools in generation 16. The separate earlier sensorless camera configuration has also been boot-tested. The complete private installer then booted directly from a freshly written SD card as generation 1, with the expected 923-store-path closure, zero failed units, zero kernel taint, and no electrical protection alarms during full acceptance. The earlier installed generations are historical, not rollback entries on the fresh card. See [hardware validation](validation.md) for the test record.

## Main module entrypoint

The original Nano now selects a dedicated backend through the root flake's
`nixosModules.default`: set `hardware.nvidia-jetpack.som = "nano"`. Nix builds
the pinned kernel source automatically; `nano.kernelBundle` is now an
optional checked override. The optional matching sensorless TPG module is
produced in the same source build. The optional
`nano.desktop.enable`, `nano.usbGadget.enable`, and
`nano.sensorlessCamera` options reuse the independently tested recipes in
this directory. See the [main module configuration example](../../README.md#original-jetson-nano-experimental).
The separate image flake remains available for baseline/fallback builds.

## Layout

- [Private installer template](../../templates/nano-b01/README.md): source-built host configuration and complete regular-file SD image.
- [wayland.md](wayland.md): opt-in Tegra UDRM bridge and isolated hardware Weston/EGL test.
- [frameworks.md](frameworks.md): optional CUDA-compatible numeric OpenCV and legacy ONNX Runtime packages.
- [cuda.md](cuda.md): standard Nixpkgs CUDA 11.4 package scope, setup hooks, application examples and compatibility limits.
- [port/](port/README.md): pinned source build for the kernel, in-tree modules, both reference B01 device trees and matching optional TPG module.
- [image/](image/README.md): NixOS root filesystem flake, legacy ext4 image assembly, board firmware, CUDA, inference, graphics and multimedia packages, and executable correctness tests.

This is a source-only checkpoint. Compile the kernel bundle locally, supply your own SSH public key and console password hash, and let Nix fetch the pinned NVIDIA packages. No proprietary binaries, kernel build artifacts, boot images, device credentials, or machine-local logs are distributed in this branch. The exact patch series is fetched from its pinned source and is not vendored.

**Experimental only.** The legacy kernel and proprietary userspace require ongoing security maintenance. Do not run upstream's Xavier/Orin UEFI flashing scripts on this board. This work uses the stock Nano firmware and has not written QSPI, eFuses or firmware settings.

Credit: [igsova/jetson-nano-ubuntu-26](https://github.com/igsova/jetson-nano-ubuntu-26), whose JetPack 5 kernel port and test recipes made this bring-up possible. Source revisions, NAR hashes and license notices are preserved in the respective flakes. NVIDIA downloads remain subject to their vendor licenses.
