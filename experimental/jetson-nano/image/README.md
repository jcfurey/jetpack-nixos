# P3450 B01 NixOS image and compute packages

## Recommended: source-built main-flake installer

Use the [private Nano installer template](../../../templates/nano-b01/README.md)
to lock the main flake, provide your own SSH public key/password hash
and supply the separately licensed, SHA-256-pinned compressed boot
template. No local kernel bundle is necessary for either template
profile.

```sh
mkdir nano-install && cd nano-install
nix flake init -t github:jcfurey/jetpack-nixos/jetson-nano-p3450-port#nano-b01
# Supply nano-port.pub, console-password.hash and nano26-2026.12.img.xz.
nix flake lock "path:$PWD"
nix build "path:$PWD#nixosConfigurations.nano-b01-full.config.system.build.nanoSDCardImage" -L
```

The output contains a complete regular `nano-b01-nixos.img`, validation
log and JSON manifest. The assembler verifies the exact Nix closure
paths, Nix database registration, extlinux boot files, GPT and all 13
stock boot partition hashes, and compares the APP bytes with the Nix
rootfs. The compact default provides 2 GiB beyond the rootfs; set
`hardware.nvidia-jetpack.nano.sdCard.diskBytes` to a measured card
capacity to prepare an exact-size image. The build never opens a block
device. The new full profile adds the bounded Wayland tools,
`nano-acceptance --full`, and `nano-python` (the isolated common Python
environment). It does not start a desktop or camera daemon at boot.

The older standalone flake instructions below remain available for
reproducing the initial bring-up. The complete exact-capacity full
profile has also booted from a freshly written card and passed all 17
non-root hardware acceptance checks; see the [validation record](../validation.md#fresh-full-profile-sd-boot-and-hardware-acceptance).

The root flake now also exposes this backend through [the main original Nano module](../../../README.md#original-jetson-nano-experimental), with an automatic pinned source-built kernel (or explicit checked override) and optional `nixosModules.nanoSDImage` rootfs builder. The standalone image flake below remains a reproduction/fallback route.

This flake packages the tested kernel bundle, NVIDIA R32.7.6 firmware, R35.6.5 compute and headless graphics driver, CUDA 11.4 development toolkit, cuBLAS 11.6.6.84, cuDNN 8.6.0.166 and TensorRT 8.5.2. It was built with Nixpkgs revision `714a5f8c4ead6b31148d829288440ed033ccc041`; nvcc uses GCC 11.5 from historical Nixpkgs `50ab793786d9de88ee30ec4e4c24fb4236fc2674` rewrapped with the current libc and binutils.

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

An optional final argument specifies the exact target card capacity in bytes so APP can span the full device. The assembler is deliberately restricted to regular files and refuses existing output or block device paths. It validates GPT layout, ext4 features, extlinux, boot partitions and rootfs bytes. The original successful initial boot used a separately validated 58 GiB microSD with stock firmware already on the Nano. The base image was written only to an explicitly confirmed spare card. **The new main-flake template assembles and verifies a full all-in-one image; see the current hardware validation record for fresh-boot acceptance.** Carefully verify hardware, firmware and the target card before doing any write.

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

The SHA-256-pinned input manifests source the official NVIDIA R35.6.5 JetPack 5 ARM64 driver and toolkit and CUDA 11.4 library debs, while `firmware.nix` fetches original R32.7.6 firmware. Nix extracts data, retains the vendor copyright notices and patches load paths, resolving required ELF dependencies. The TensorRT development package includes official cuDLA linkage dependencies; the original Nano has no DLA accelerator. Development headers and shared libraries are included, not static archives. The graphics module adds the matching graphics vendor driver without changing the existing compute driver.

The TensorRT tests use a deterministic synthetic ONNX network and reference outputs from the MIT-licensed reference project (license notices in the test directories). The C++ SDK and CLI are currently validated; TensorRT Python bindings, modern Python ML wheels, other CUDA SDK math libraries, CUDA 12, window-system presentation and camera remain future work.


## Headless accelerated graphics

`graphics.nix` extracts the required EGL, OpenGL/GLX and Vulkan libraries, display-controller ABI and NVIDIA TLS library from the same pinned R35.6.5 core/3d-core debs as CUDA. Following upstream jetpack-nixos' 3d-core approach, it makes a separate `libnvos_3d.so` SONAME and renames `NvOsLibraryLoad` in the graphics closure so dynamic loads use that closure's RUNPATH. The original CUDA driver and the inference packages are unchanged. All required ELF dependencies resolve against the pinned libraries and Nixpkgs GLVND/libX11/libXext/libxcb/libdrm.

`graphics-module.nix` installs the graphics package through `hardware.graphics.extraPackages`. Plain NixOS loader discovery uses `/run/opengl-driver/share/glvnd/egl_vendor.d/10_nvidia.json` and `/run/opengl-driver/share/vulkan/icd.d/nvidia_icd.json`, each pointing to an absolute Nix store library. The module grants the existing `video` group access to the Tegra display-controller nodes, which the driver needs even for offscreen rendering; other device permissions are unchanged. It does not enable an X server, compositor or a display manager.

Run on the physical Nano:

```sh
nano-egl-check              # EGL/OpenGL ES and desktop OpenGL, plus CUDA coexistence
nano-vulkan-check           # Vulkan compute, exact 4 MiB buffer readback
nano-vulkan-render-check    # native C client, offscreen graphics pipeline/readback
vulkaninfo --summary        # standard Vulkan tools are installed
```

The tests discard DISPLAY/WAYLAND_DISPLAY, LD_LIBRARY_PATH and API-specific driver override variables, validate the NVIDIA device, and check the actual rendered pixels/shader outputs. The Vulkan render client and shaders are built from source using Nixpkgs Vulkan headers, loader and glslang. The modified reference probes retain their MIT license notices. These are headless correctness tests, not a complete conformance suite: GLES 3.2 and GL 4.6 are reported versions; desktop OpenGL is tested through EGL with a compatibility context. Vulkan presentation/swapchain rendering, native Xorg/GLX and Wayland/GBM integration and physical HDMI remain separate tasks.


## R35 hardware multimedia — Tegra210 target repair

The video stack uses **only R35.6.5 multimedia userspace**. It does not install a legacy R32 codec stack or mix different NVIDIA driver releases. The stock R32.7.6 board/engine firmware remains unchanged as in previous milestones.

`video-sources.json` pins the NVIDIA R35 gstreamer, multimedia, multimedia-utils and nvsci packages by SHA-256. `video-library-manifest.json` selects the necessary libraries and their SONAME aliases. `video.nix` reuses the existing R35 compute/graphics drivers and CUDA runtime, patches ELF dependencies, and builds the reference MIT-licensed V4L2 plugin-path and VIC configuration-correction shims. The selected GStreamer elements are `nvvidconv`, `nvv4l2decoder`, `nvv4l2h264enc`, `nvv4l2h265enc`, and `nvjpegdec`. Nixpkgs GStreamer 1.26.11 and its normal plugins provide parsing and independent software references.

### H.264 compatibility

The original R35.6.5 H.264 encoder crashes on Tegra210. Diagnosis showed an internal allocation/registration mismatch: an architecture-specific branch skipped auxiliary-surface allocation although later encoder paths required it. `video-tests/patch-h264-t210.py` restores the existing checked allocator for this exact NVIDIA library build. It validates the full original ELF SHA-256 and expected instruction before modifying the private build copy; no installed binary is edited in place and no proprietary ELF is redistributed. The resulting package is named `35.6.5-t210.2`. The launcher rejects non-Tegra210 devices.

**Use an explicit compatible H.264 preset: `preset-level=4` (SlowPreset).** Baseline, Main and High profiles all passed the 720p inter-frame correctness check with this preset; High also passed at 1080p. The original UltraFast/Fast settings produced visibly incorrect P-frame luma on Baseline/Main, even after the allocation fix. Baseline MediumPreset passed at 720p, and High also passed with the original preset in a separate experiment. The current conservative acceptance configuration is SlowPreset, not an assertion that every hardware preset and control is fixed. The vendor plugin's native property defaults have not been rewritten; callers must request a validated preset.

Example (synthetic input, H.264 High, valid inter-frames):

```sh
nano-r35-video gst-launch-1.0 videotestsrc num-buffers=60 ! \
  'video/x-raw,format=I420,width=1920,height=1080,framerate=30/1' ! \
  nvvidconv ! 'video/x-raw(memory:NVMM),format=I420' ! \
  nvv4l2h264enc profile=4 preset-level=4 bitrate=8000000 ! \
  h264parse ! filesink location=test.h264
```

The launcher sets process-local library and plugin search paths, a distinct GStreamer registry, the R35 EGL manifest and the two compatibility shims. It does not install global library overrides. The existing `video` group receives access to just the five codec/VIC nodes. No camera stack, daemon, physical camera access, firmware update or desktop service is enabled.

### Reproduce hardware checks

```sh
nano-video-check all
NANO_VIDEO_TEST_SIZE=1080p nano-video-check h264
NANO_VIDEO_H264_PROFILE=baseline nano-video-check h264
NANO_VIDEO_H264_PROFILE=main nano-video-check h264
```

The default test uses High profile and SlowPreset for H.264. All 12 synthetic raw frames are compared, each plane independently, against independently decoded or source frames. The H.264 stream test inspects the actual SPS profile and slice types; a test that produces only I-frames cannot masquerade as working inter-frame encoding. Codec/VIC runtime-power counters must increase and every NVIDIA library loaded must come from the pinned target-version packages (including the NVIDIA V4L2 codec plugin on encode/decode). These are short correctness tests, not a sustained throughput/codec-conformance claim. A cold first NVDEC open may wait on the vendor kernel's firmware fallback; the probe bounds discovery/pipeline time.

Flake outputs: `video-libraries`, `video-r35`, `video-check`. CSI cameras, physical display presentation and other vendor multimedia elements remain unvalidated.


## Experimental camera / sensorless VI test configuration

The default `nano-b01` configuration retains its generation-7 device tree and does not start a camera daemon. Camera work is intentionally separate: `camera.nix` packages the pinned R35.6.5 camera libraries, `nvargus-daemon`, `nvarguscamerasrc`, the Argus client and a non-capturing enumeration probe. It uses the same R35 graphics, compute and multimedia packages. Following upstream jetpack-nixos' camera packaging, the library-local EGL path redirect removes the hardcoded Debian path. No Debian service or tuning daemon is installed.

```sh
nix build "path:$PWD#packages.aarch64-linux.camera-check" -L -o result-camera
nix build "path:$PWD#packages.aarch64-linux.camera-runtime" -L -o result-camera-runtime
./result-camera/bin/nano-camera-check inspect
```

The inspect test is plugin discovery, not an assertion of sensor support. NVIDIA documents the distinction between raw V4L2 capture and the ISP-backed Argus path in its [R35 camera software guide](https://docs.nvidia.com/jetson/archives/r35.4.1/DeveloperGuide/text/SD/CameraDevelopment/CameraSoftwareDevelopmentSolution.html). `nano-camera-check enumerate` is a separate, non-capturing libargus API probe requiring a running camera daemon. The service must be started explicitly with a defined HOME/cache directory; it is not enabled by any of these configurations. On the original camera-disabled generation, the R35 daemon listened on its local Unix socket but failed to initialize a camera provider because the VI/bandwidth kernel interfaces were absent.

The [reference kernel port](https://github.com/igsova/jetson-nano-ubuntu-26) deliberately disables its camera path. The existing R35 kernel nevertheless contains Tegra210 VI2/CSI code and IMX219/IMX477 sensor modules, as well as the internal test-pattern generator. The reference multi-SoC kernel config builds the generic TPG module from the T186 implementation. Do **not** load that module on Tegra210. `port/build-tpg-t210.sh` builds the existing T210 implementation under a distinct name, adding a board/initialization guard. The camera test DT overlay enables VI and the camera bandwidth manager, uses the R35 memory-controller VI IOMMU swgroup and the existing PMC VENC power domain, and allocates a single internal TPG channel. It leaves the external sensor bus, ISP and physical sensor channels disabled, preserving all other base DT settings.

### Prepare the opt-in sensorless candidate

Use the exact patched kernel tree and prepared Kbuild output that built your running kernel, with the same ARM64 cross compiler and host GCC. The tool compiles a module with the matching symbol versions and vermagic; it neither changes the baseline kernel nor loads anything.

```sh
../port/build-tpg-t210.sh /path/to/patched/kernel /path/to/kbuild /path/to/new-tpg-build
mkdir -p tpg-bundle
cp /path/to/new-tpg-build/nvhost-vi-tpg-t210.ko tpg-bundle/
(cd tpg-bundle && sha256sum nvhost-vi-tpg-t210.ko > SHA256SUMS)
nix build "path:$PWD#nixosConfigurations.nano-b01-tpg.config.system.build.toplevel" -L -o result-tpg
```

The optional `nano-b01-tpg` output uses the same prebuilt kernel and stock firmware, but generates a separate device tree. The unmodified default system remains the supported experimental baseline. This is a boot-time DT change: preserve the known-good extlinux generation and ensure access to the boot menu before trying the candidate. **Never load TPG on a board with the unmodified camera-disabled tree.**

After booting only the sensorless candidate, the non-root prerequisite check must succeed before loading the module:

```sh
nano-tpg-check prerequisites
# insmod only the exact module path printed by the prerequisite check
# Once loaded, verify that the test node is the TPG, not a physical camera:
nano-tpg-check inspect
nano-tpg-check capture
```

The capture probe selects only an explicitly named TPG video node, verifies that the DT has zero physical channels and a single internal TPG channel, and captures twelve **1920x1080 RGB4** frames with `test_pattern=2,low_latency_mode=1`. It checks negotiated format/stride, exactly 99,532,800 bytes, variation including black and white color patches, and identical full-frame hashes across the static pattern. This specific mode passed repeated hardware tests. RAW Bayer (RG10) and the original non-low-latency path are **not** validated: both could return blank buffers and generate frame-start or memory-write syncpoint timeouts. The initial 720p Bayer request was rounded to 1080p by the driver.

On the corrected VI-enabled generation, the R35 Argus daemon successfully served a native camera-provider client; it reported zero cameras (no physical sensors wanted or connected), despite warnings during sensor/TPG discovery. The TPG did not enumerate as a working Argus sensor. This validates camera-provider IPC and enumeration only, not ISP capture. External sensors, CSI electrical lanes, sensor timing, camera I2C, ISP, Argus capture and continuous performance still require separate work.


## Experimental X11 / native window presentation

The reference port's NVIDIA Xorg driver needs the Xorg 1.20 video-driver ABI. The pinned Nixpkgs X server is 21.1 (a different ABI). To exercise the target R35.6.5 driver independently, `display.nix` packages the reference's exact SHA-256-pinned [Ubuntu Xorg 1.20.13 package](https://ports.ubuntu.com/ubuntu-ports/pool/main/x/xorg-server/) (video ABI 24.1), the matching R35 `nvidia_drv.so` and `libglxserver_nvidia.so`, and the existing compute and graphics libraries. All required ELF dependencies resolve against the current Nixpkgs closure. The GPU userspace remains R35.6.5; no R32 graphics library or X driver is installed. NVIDIA describes this X11 display path and RandR mode selection in its [R35 X Window System guide](https://docs.nvidia.com/jetson/archives/r35.2.1/DeveloperGuide/text/SD/WindowingSystems/XWindowSystem.html).

**Compatibility test only:** this frozen Xorg build is not a maintained general-purpose desktop server. It is not installed into the default system, enabled at boot, or exposed on a network. Keep the test local, isolated, authenticated and time-bounded. A production desktop needs a maintained ABI-compatible server or a newer-driver/ABI migration.

```sh
nix build "path:$PWD#packages.aarch64-linux.display-tools" -L -o result-display
```

On the Nano, with no other X server using display :1 or VT7, create a private local Xauthority cookie, start a bounded transient service and run the non-root client checks. Do not disable X access control.

```sh
tools="$(readlink -f result-display)/bin"
umask 077
work=$(mktemp -d)
touch "$work/Xauthority"
"$tools/xauth" -f "$work/Xauthority" add :1 MIT-MAGIC-COOKIE-1 "$(mcookie)"
sudo "$tools/nano-x11-start" "$work/Xauthority" "$work/Xorg.log" headless
# Once the local X server is ready:
DISPLAY=:1 XAUTHORITY="$work/Xauthority" "$tools/nano-x11-check" all
DISPLAY=:1 XAUTHORITY="$work/Xauthority" "$tools/nano-x11-check" vulkan
sudo systemctl stop nano-x11-local
# Review the server log if desired; clean up the private test directory.
```

The wrapper uses an ephemeral systemd service with a 180-second runtime limit, `-nolisten tcp`, a private Xauthority cookie, and a service-local read-only bind mount from the Nix xkbcomp package to the binary's hardcoded `/usr/bin` location. It does not create a global `/usr/bin/xkbcomp` shim. Tests verified that an unauthenticated client was rejected and TCP port 6001 was not listening. The headless configuration supplies a 1280x720 virtual X11 screen when no HDMI sink is connected. Input auto-detection is disabled; no desktop session, login manager or physical keyboard/mouse support is enabled.

GLX and EGL clients create their own 128x128 windows and render a four-color synthetic pattern with the NVIDIA GPU. The checks compare all 16,384 pixels in the rendered back buffer and in the X11 window after buffer swap; they check vendor/renderer identity and mapped NVIDIA library provenance. The Vulkan test uses the existing Nixpkgs Vulkan tools to complete a bounded 60-frame Xlib FIFO swapchain demonstration on the NVIDIA GPU (a presentation smoke test, not a pixel-exact Vulkan window test). No global library search-path override or software renderer is used for clients.

For physical HDMI testing, after connecting a real screen use `nano-x11-start ... physical` instead of `headless`, then `nano-x11-check physical` with the same DISPLAY/XAUTHORITY. It asks the driver to select the real EDID mode, verifies that HDMI-0 is connected, renders/checks a full-screen GLX color pattern, and holds the pattern for 25 seconds for visual confirmation. The physical mode is deliberately separate from the synthetic headless screen; it does not force an EDID or claim an active sink when one is absent.


The separate physical-mode test has now been exercised with a real connected HDMI monitor at its preferred 1920x1080 60 Hz mode. Both full-screen GLX trials matched all 2,073,600 back-buffer and X-window pixels. Native X11 EGL/GLES and the 60-frame Vulkan Xlib FIFO presentation test also passed with the monitor active. The Tegra display-controller log corroborated HDMI hotplug, EDID and the 148.5 MHz pixel/TMDS clock. This is a hardware mode-setting and application-side presentation test; an external optical or capture-card measurement was not made. DPMS/blank-wake reliability, HDMI audio, DisplayPort, Wayland and desktop input remain separate work.


## Optional Xfce/LightDM desktop candidate

`nano-b01-desktop` is a separate NixOS configuration. It leaves the normal `nano-b01` output and the sensorless TPG test configuration unchanged. The same R35.6.5 NVIDIA display/compute/video libraries and tested Xorg 1.20.13 executable are reused. `desktop.nix` adds the reference's pinned Xorg ABI-24 libinput 0.29.0 driver and input-class configuration, linked to current Nixpkgs libinput. Normal udev/logind discovery is enabled only in the desktop Xorg configuration. No broad input-node permission rules are added.

The candidate uses NixOS's standard Xfce module, LightDM GTK greeter, PAM authentication and session wrapper, with autorestart and autologin disabled. The desktop Xorg launcher requires LightDM's authorization file, rejects disabling access control, and disables TCP transport. Its XKB bind mount is private to the X server process; LightDM and logged-in applications retain normal filesystem paths. Modern Xorg/input modules are not selected. LightDM sets its documented `logind-check-graphical = false` because the legacy tegradc framebuffer lacks a DRM master-of-seat device even with functional HDMI. This affects the graphical-seat start check only, not PAM, logind seat/input management or Xauthority. Audio and removable-storage auto-mounting remain disabled in this experimental desktop configuration. Xfce screensaver and experimental Wayland session are disabled. A bounded DPMS blank/wake cycle has passed at the greeter; desktop-session idle policies remain unvalidated.

Build on the host:

```sh
nix build "path:$PWD#nixosConfigurations.nano-b01-desktop.config.system.build.toplevel" -L -o result-desktop
```

The candidate still defaults to **multi-user.target**, with the display manager manually started only, no restart on failure, and a five-minute runtime cap for the initial test. Keep the existing known-good generation available. After confirming appropriate electrical power and attaching keyboard/mouse, a carefully staged test activation can start LightDM with `sudo systemctl start display-manager`; use the existing local user/password and the normal login screen. As the authenticated desktop user, `nano-desktop-check` checks the running session/WM/panel/desktop processes, display mode and names of enumerated input devices, without recording typing or pointer events. The host-side authenticated virtual Xfce session smoke test passed; the final candidate adds about 2.00 GiB of uncompressed NAR data over generation 7. After switching to barrel power, the corrected candidate was imported, temporarily activated with the boot default unchanged, and the authenticated HDMI greeter and DPMS blank/wake passed. The Xorg input driver loaded and enumerated the onboard gpio-keys device. A second bounded hardware trial launched Xfce as the already authenticated SSH user on an isolated local Xorg display with a private Xauthority cookie, disposable home and separate session D-Bus. Xfwm4, panel, desktop and native GLX/EGL/Vulkan window presentation all passed at 1080p60. This is not a LightDM user-login test; actual graphical PAM login and USB keyboard/mouse interaction remain untested.

### Electrical protection: OC ALARM

The connected-display work exposed repeated `soctherm: OC ALARM 0x00000001` messages while the original Nano B01 was powered from a host micro-USB port. The GPU/CPU temperatures were around 31.5–34 C, so electrically inadequate delivery (current limit or voltage sag), rather than heat, is the likely issue. The kernel alarm does not by itself distinguish voltage sag from current-threshold events. The current port does not expose a working INA3221 input-current/voltage reading. **Do not mask or raise protection limits.** NVIDIA describes the protection in its [Nano power management guide](https://docs.nvidia.com/jetson/archives/l4t-archived/l4t-3275/Tegra%20Linux%20Driver%20Package%20Development%20Guide/power_management_nano.html) and the recommended barrel-powered USB device-mode arrangement in its [original Nano setup guide](https://developer.nvidia.com/embedded/learn/get-started-jetson-nano-devkit#headless).

The new `power-status` flake package is a read-only helper: `sudo nano-power-status` reports boot/recent OC counts and available temperature readings; exit 3 indicates a recent alarm, not a failed tool. No governor, clock, voltage or thermal/current limit is changed. A zero recent count is not proof of adequate power. For a sustained load use the correct regulated 5 V supply appropriate for the B01, with the power-select arrangement changed only when unpowered. Keep USB for data if using the designated barrel supply.
