# Hardware validation record — 2026-12-08 to 2026-12-10

These are the results obtained on an original Jetson Nano 4 GB P3450, B01. They are test results, not a claim of NVIDIA official support or exhaustive production qualification.

## Kernel and boot

- All 27 reference patches applied to pinned R35.6.0 kernel. GCC 13.4.0 cross-build produced 1,101 modules; checked the 5.10.216-tegra release, nvgpu vermagic, nvmap dependency, both B01 DTBs, EMC phandle 0x21 and output checksums.
- Built initial ARM64 NixOS 26.05 rootfs with legacy ext4 features; filesystem fsck succeeded, extlinux paths, kernel, initrd, primary DTB and raw XUSB firmware were checked. Verified all 13 stock boot partition bytes and rootfs bytes after writing the authorized microSD.
- Actual hardware boot succeeded with the R32.7.6 boot firmware untouched. Linux 5.10.216-tegra and T210/B01 compatible strings were reported. USB networking and key-authenticated SSH worked. The legacy iptables firewall change was tested, activated with a fallback timer and saved.
- At initial boot, physical Ethernet, CSI, hardware video, display, and desktop graphics remained unvalidated. The following milestones add headless graphics and hardware multimedia.

## CUDA 11.4

Actual non-root GPU checks showed NVIDIA Tegra X1, compute capability 5.3, CUDA driver/runtime version 11040. Driver and runtime context creation, PTX JIT, memory transfer and vector-add ran at counts 1, 255, 256, 257, 50,000 and 1,048,579. Every compared result matched, including 64 launches of the largest case. NVRTC compiled compute_53 PTX; native nvcc compiled CUDA/C++ targeting sm_53. Both passed. The nvcc wrapper was fixed to use canonical argv0, preserving its relative paths through the NixOS system-profile symlink. Normal-profile compilation with LD_LIBRARY_PATH removed and execution passed after reboot into generation 4.

## cuBLAS, cuDNN and TensorRT

The three inference package derivations built with **zero unresolved ELF dependencies**. The fourteen NVIDIA input archives matched their pinned SHA-256 hashes. The development program compiled natively and successfully instantiated the cuBLAS/cuDNN contexts and TensorRT runtime, builder and ONNX parser. It confirmed DLA cores = 0.

Results of the installed checks after reboot into generation 5:

| Check | Result |
|---|---|
| CUDA driver/runtime | PASS |
| cuBLAS version 11606 (four SGEMM shapes up to 1024x1024x1024) | PASS, zero checked mismatches |
| cuDNN version 8600 (two convolution shapes, two algorithms each) | PASS, zero checked mismatches |
| CUDA/NVIDIA mapped library provenance | PASS |
| Native inference C++ SDK and dynamic linkage | PASS |
| TensorRT 8.5.2 ONNX FP32 build and inference | PASS, scaled error 8.42e-7 |
| TensorRT FP32 serialized engine reload | PASS, scaled error 8.42e-7 |
| TensorRT FP16-enabled build and inference | PASS, scaled error 8.42e-7 |
| TensorRT FP16-enabled serialized engine reload | PASS, scaled error 8.42e-7 |

cuBLAS/cuDNN reference probes compare all small outputs and evenly spread samples of large outputs. TensorRT independently compares all ten outputs for each fixed input against precomputed reference results (FP32 tolerance 1e-3, FP16-enabled tolerance 5e-2). FP16-enabled builds allow TensorRT to choose FP32 tactics; the test does not prove that all layers run in half precision. Unsupported tactic warnings were observed, but selection of working GPU tactics and inference completed successfully. All four TensorRT runs used the normal RPATHs without global LD_LIBRARY_PATH overrides.

Inference milestone boot status: NixOS generation 5, `systemctl is-system-running` = `running`, zero failed units, SSH/firewall/DHCP/USB gadget active, 4.6 GiB used and 51 GiB free on the 58 GiB APP partition. GPU temperature after the short tests was approximately 33.5 C.

At this milestone, the validated system had been installed through an initial SD card build and successive NixOS generation updates; a newly built all-in-one installer was boot-tested later (see the 2026-12-10 record below). No QSPI, eFuses, or other boot firmware settings were modified. Previous generations remained available for rollback.


## Headless graphics milestone — 2026-12-09

Generation 6 introduces the R35.6.5 graphics libraries and NixOS vendor manifests without changing any generation-5 CUDA or inference library store paths. All ELF dependencies resolved. The native Vulkan test and its GLSL shaders built successfully in Nix; all new graphics package derivations were also evaluated from the sanitized fork source.

Results after reboot, as non-root, with no DISPLAY/WAYLAND_DISPLAY, LD_LIBRARY_PATH or EGL/Vulkan driver override:

| Check | Result |
|---|---|
| EGL device-platform initialization | PASS, EGL 1.5 NVIDIA |
| GLES framebuffer clear, shader gradient and triangle | PASS, OpenGL ES 3.2 reported |
| Desktop OpenGL compatibility-context render through EGL | PASS, OpenGL 4.6.0 reported |
| GL gradient readback | PASS, all 4,096 pixels within UNORM tolerance on both APIs |
| 200 blended 1024x1024 draws per GL test | PASS |
| CUDA memory allocation/fill/readback in the GLES test process | PASS, 1 MiB |
| Vulkan physical device, compute shader input/output | PASS, Vulkan 1.3.212, all 1,048,576 uint32 values exact |
| Native Vulkan graphics pipeline, shader gradient readback | PASS, all 4,096 RGBA8 pixels within ±1 UNORM rounding tolerance |
| Mapped NVIDIA graphics/compute library provenance | PASS |
| Regression: CUDA driver/runtime vector-add | PASS |
| Regression: cuBLAS and cuDNN | PASS |
| Regression: TensorRT FP32/FP16-enabled build and reload | PASS, all four output checks |

The graphics probes identified the NVIDIA Tegra X1 (nvgpu) integrated GPU, not a software renderer. Vulkan reports loader 1.4.341, driver API 1.3.212 and driver 35.6.5. API version reporting and these tests do not establish exhaustive conformance. Desktop OpenGL used a compatibility context; EGL tests check offscreen rendering and CUDA coexistence, not CUDA-GL interop. Vulkan graphics drew to an offscreen attachment and did not exercise swapchain presentation.

Final boot status: generation 6, changed boot ID, system `running`, zero failed units, SSH/firewall/DHCP/USB gadget active. Display-controller nodes have video-group permissions applied automatically at boot. 4.9 GiB used, 50 GiB free, GPU approximately 28 C after the short tests. Generations 1–5 retained. No firmware reflash. Window-system integration, physical display output and CSI camera remain unvalidated. Multimedia is covered in the next milestone.


## R35.6.5 hardware multimedia milestone — 2026-12-09

Generation 7 adds only the target R35.6.5 multimedia stack to the existing R35 compute and graphics libraries (GStreamer 1.26.11). The original R35 H.264 encoder's Tegra210 allocation mismatch is corrected at package build time; the patch is guarded by the exact vendor library hash and expected instruction. The build resolved all ELF dependencies. The launcher isolates search paths and limits the compatibility stack to Tegra210. No legacy R32 multimedia package was installed, and the stock R32.7.6 firmware was untouched.

All six 720p hardware tests passed as the ordinary user after the generation-7 reboot, with twelve synthetic frames checked against independent source or software-decode references. These are observed correctness results, not throughput benchmarks:

| Check | Engine active-time increase | Result |
|---|---:|---|
| VIC raw I420 round trip | 343 ms | All 12 YUV frames exact |
| NVDEC H.264 | 282 ms | All 12 YUV frames exact |
| NVDEC H.265 | 284 ms | All 12 YUV frames exact |
| NVENC H.265 | 131 ms | Y/U/V PSNR 50.9/58.2/58.5 dB |
| NVJPG decode | 280 ms | Y/U/V PSNR 50.4/52.5/54.4 dB |
| NVENC H.264 High, SlowPreset | 135 ms | Y/U/V PSNR 51.5/63.3/63.4 dB; one I-frame and eleven P-frames |

Every hardware pipeline exited successfully, hardware runtime-power activity increased, and mapped-library checks confirmed the intended R35-only NVIDIA libraries. The H.264 checker also verified the actual SPS profile and inter-frame slice types.

Additional tests passed before activating generation 7:

| H.264 mode (all with preset-level=4) | Profile ID | I/P frames | Y/U/V PSNR (dB) |
|---|---:|---|---|
| 720p Baseline | 66 | 1/11 | 49.7/60.4/61.4 |
| 720p Main | 77 | 1/11 | 51.5/63.3/63.4 |
| 1080p High | 100 | 1/11 | 38.2/48.8/48.5 |

**Known limitation:** Baseline and Main in the original UltraFast/Fast presets produced incorrect P-frame luma. SlowPreset (explicit `preset-level=4`) passed all three tested profiles. The patch does not change the plugin's preset property defaults or establish correctness for untested controls, resolutions, formats, or long-running streams. A cold first decoder discovery can be delayed by the existing kernel firmware fallback. See [the multimedia recipe and tests](image/README.md#r35-hardware-multimedia--tegra210-target-repair).


Final acceptance: booted generation 7 with a new boot ID, kernel 5.10.216-tegra, system `running`, zero failed units, SSH/firewall/DHCP/USB gadget active and all five multimedia device nodes automatically accessible to the video group. Existing CUDA driver/runtime, cuBLAS/cuDNN, Vulkan graphics rendering and all four TensorRT FP32/FP16-enabled build/reload output checks passed after reboot. The APP filesystem uses 5.8 GiB with 49 GiB free, GPU temperature was 33.5 C after the tests. Generations 1–6 remain available for rollback. All three new flake package derivations evaluated from the sanitized source, matching the built derivations. No legacy multimedia closure, proprietary binaries, runtime logs or credentials are included in the fork.


## Sensorless CSI / Argus milestone — 2026-12-09

No CSI camera was connected, so the test used the Tegra210 hardware's internal pattern generator, not a software GStreamer source or live camera. The reference port disabled its camera nodes; the pinned R35 source still contains VI2, CSI, the T210 TPG implementation and the IMX219/IMX477 drivers. The original multi-SoC config selected the T186 TPG implementation. The separate GPL module was built against the exact prepared kernel with the T210 code and a board/initialization guard; ARM64 ELF, matching vermagic and symbol versions were checked. The module is manually loaded only after the VI and bandwidth-control checks pass.

The test generation uses the same kernel image, boot firmware and compute/video closures as generation 7. The overlay changes only VI status, the IOMMU provider/swgroup and PMC VENC power domain, the number of external/internal channels, and camera bandwidth-manager status. The first trial (generation 8) reached userspace and registered the bandwidth controller but VI's legacy power domain caused a deferred probe timeout. The corrected overlay replaced that reference with the existing PMC VENC domain. Generation 9 booted successfully, bound VI and registered /dev/nvhost-vi, /dev/media0 and /dev/tegra_camera_ctrl. A manually loaded T210 TPG module created the `tegra-video` capture node named `vi-output, tpg-0`.

| Test | Result |
|---|---|
| Matching R35.6.5 camera runtime and official Argus headers | Built; zero unresolved ELF dependencies |
| NVIDIA GStreamer camera element discovery | PASS |
| VI IOMMU, power domain, bandwidth controller, driver bind | PASS |
| Sensorless hardware RGB4 capture (1920x1080, Color Patch, low-latency mode) | PASS, twelve frames per run, 99,532,800 bytes, 32 sampled colors and identical complete-frame SHA-256 hashes |
| R35 Argus native provider and device enumeration after VI bring-up | PASS, version 0.99.3.3 (multi-process), zero attached devices |
| Default non-low-latency capture path, RG10 Bayer capture | Incomplete; intermittent blank buffers / synchronization timeouts |
| Actual IMX219/IMX477 detection, electrical CSI lanes, I2C timing, ISP, Argus streaming | Not tested |

Argus provider creation initially failed with the camera-disabled tree. With VI and camera bandwidth control enabled, it returned a genuine successful zero-device enumeration. It still emitted warnings while attempting to discover unavailable physical sensor nodes and the TPG sensor implementation; this is not a successful Argus capture. The daemon was tested as a bounded transient service, then stopped. The camera module is not enabled in the default board configuration, and the external sensor bus and ISP remain disabled in the sensorless candidate. The unsigned experimental kernel module causes the normal out-of-tree/module-signature taint; it is not loaded automatically.


Final verification: three final capture checks (two direct-source runs and the final packaged checker run on the boot-tested generation-9 device tree) each passed all twelve frames, for 36 complete frames with identical full-frame hashes. CUDA driver/runtime vector-add, native Vulkan rendering and R35 H.264 High/SlowPreset inter-frame checks also passed in that environment. The final source-derived candidate has exactly the same kernel and corrected DTB as generation 9 and is retained on this board as optional generation 10, with the validated capture checker; generation 10 was not separately rebooted. Generation 7 was restored as the default, and the board was rebooted back into its original camera-disabled baseline. It settled at `running`, zero failed units, SSH/firewall/DHCP/USB gadget active, 49 GiB free, camera test interfaces and transient Argus socket absent. No boot firmware was changed. The temporary host ARM64 emulator registration was removed and the dedicated builder stopped with its cache retained.


## X11 window-system milestone — 2026-12-09

The R35 NVIDIA display modules were packaged with the reference's pinned Ubuntu Xorg 1.20.13 (video ABI 24.1) in a separate experimental derivation. The default NixOS 26.05 X server and graphics/compute packages were not replaced. The original display-controller/HDMI device tree and kernel were unchanged. The first isolated Xorg launch initialized NVIDIA and GLX but failed virtual keyboard startup because the Ubuntu binary hardcodes /usr/bin/xkbcomp. A service-local read-only bind of the Nix xkbcomp binary directory fixed that issue, with no global path change. All ELF dependencies resolved.

The final authenticated, local-only X11 test used an HDMI-disconnected virtual screen (1280x720). An ordinary non-root user ran the following:

| Check | Result |
|---|---|
| R35 NVIDIA DDX and server-side GLX modules | PASS, mapped target 35.6.5 versions |
| X11 connection with private Xauthority | PASS; unauthenticated client rejected |
| TCP X11 listener | Absent |
| Native GLX direct rendering | PASS, GLX 1.4, OpenGL 4.6.0, NVIDIA Tegra X1 (nvgpu) |
| GLX back buffer and X11 swap/window readback | PASS, all 16,384 pixels exact within tolerance |
| Native X11 EGL window and GLES rendering | PASS, EGL 1.5/GLES 3.2, NVIDIA Tegra X1 |
| EGL back buffer and X11 swap/window readback | PASS, all 16,384 pixels exact within tolerance |
| Vulkan Xlib FIFO swapchain | PASS, bounded 60-frame vkcube run on NVIDIA Tegra X1 |

Server and client mapped NVIDIA libraries were the expected R35.6.5 packages. Xorg emitted warnings about absent ACPI and input drivers, and an NVIDIA error-handler allocation warning, but the bounded window tests passed. Input was intentionally disabled. This validates native window-system rendering, not Wayland, display-manager/desktop input integration or physical HDMI scanout.


After the bounded X server stopped, CUDA driver/runtime, Vulkan offscreen rendering and patched R35 H.264 inter-frame correctness checks all passed. The original generation-7 system remains running with zero failed units, no Xorg lock/socket and no global xkbcomp path. The display package derivations evaluated from the sanitized source, matching the built derivations. The physical test helper was prepared for the next trial with a connected monitor.


## Connected HDMI validation — 2026-12-09

A real monitor was connected after the headless tests. Kernel hotplug state changed to 1, EDID was read, and the preferred mode was 1920x1080 at 60 Hz. The physical Xorg configuration (no forced virtual dimensions) selected the actual EDID mode. RandR reported HDMI-0 connected and active at 1920x1080/60; kernel tegradc messages confirmed unblank and the 148.5 MHz pixel and TMDS clocks.

Two independent authenticated, bounded X11 trials rendered a full-screen NVIDIA GLX color pattern, performed a buffer swap, and verified all **2,073,600** pixels of the back buffer and X11 window in each trial (zero mismatches). Each held the pattern for 25 seconds. With the connected monitor in the second trial, native EGL/GLES window readback again matched all 16,384 pixels, and the 60-frame Vulkan Xlib FIFO demo selected the NVIDIA Tegra X1 and exited successfully. No external optical measurement or capture-card comparison was performed. Both local servers stopped, leaving generation 7 running with zero failed units, 49 GiB free, no X11 lock/socket or global XKB shim, and the 1080p60 framebuffer mode. No kernel, firmware, default generation, or driver binary changed during these tests. Desktop input, power-saving/blank-wake, audio, and Wayland remain unvalidated.


## Optional desktop candidate and electrical-power note — 2026-12-09

The original Nano was powered via the host micro-USB connection. During the boot and earlier graphics work the kernel recorded 16 OC1 alarms; a later read-only check detected 17 total and one in the preceding two minutes, even without a desktop workload. The CPU/GPU were around 33.5/32 C. This is an electrical-protection indication, not evidence of overheating; voltage versus current cannot be differentiated without additional telemetry. The overcurrent protection was not disabled or modified. The packaged read-only `nano-power-status` correctly reported the recent alarm and exited 3.

The desktop work was therefore carried out in the host build container, not by running more GPU load. The final optional configuration built successfully with Xfce 4.20, LightDM GTK/PAM, the exact Xorg ABI-24 libinput driver and the prior R35 Xorg stack. Nix autoPatchelf resolved all input-driver ELF dependencies against libinput 1.31.3. Static symbol checks found all 152 required libinput symbols and 51 identified Xorg API symbols. The kernel, DTB and initrd output paths are unchanged from generation 7, as are the R35 CUDA/graphics/video store paths. Config evaluation confirms multi-user default, no automatic display-manager start, no autologin, no TCP X listener, 5-minute manual service cap and no restart loop. Audio services are disabled until that milestone.

A separate ARM64 host-container smoke test ran the packaged Xfce session as a disposable non-root user on an authenticated Xvfb display (1280x720), with the generated NixOS session D-Bus configuration. The session manager, window manager, panel and desktop process all started, the root window exposed the EWMH window-manager property, and the final packaged `nano-desktop-check` passed. This was a software virtual X server, not the Tegra Xorg launcher, physical display, LightDM/PAM login or DPMS validation. The final candidate needs 446 additional store paths (about 2.00 GiB uncompressed NAR size) relative to generation 7. The four independently exported desktop/power package derivations evaluate from the sanitized source.

Physical input and graphical-login testing remain pending: no keyboard or mouse was attached and electrical alarms remained present. The desktop system closure was built on the host but not imported/activated on the Nano. Only the small read-only power-status package was imported and exercised. Prior hardware results remain correctness observations, not sustained performance guarantees under this power arrangement.


## Barrel-power and HDMI login greeter follow-up — 2026-12-09

The original B01 was restarted using the user-confirmed regulated 5 V barrel supply and J48 power selection, with micro-USB retained for networking. Generation 7 booted normally. The optional desktop closure was imported over the USB link after checking the compressed archive SHA256 and confirming the baseline and imported store closures exactly matched the host. The boot profile remained generation 7 and an automatic timed rollback was scheduled for each temporary `switch-to-configuration test` activation.

The first physical LightDM attempt was active on D-Bus but never launched Xorg: logind reported `CanGraphical=no` despite the legacy tegradc fb0. The optional desktop module now uses LightDM's documented `logind-check-graphical = false` override. This does not disable logind or change its seat/device access policy. Only the LightDM configuration and system outputs changed. The corrected candidate built and imported successfully.

| Hardware check | Result |
|---|---|
| LightDM 1.32.0 / GTK greeter 2.0.9 | PASS; greeter connected, ordinary PAM password prompt requested for jetson, no user-login attempt |
| logind session | PASS; active X11 greeter on seat0 |
| R35.6.5 NVIDIA DDX and GLX | PASS; actual mapped libraries and HDMI-0 active at 1920x1080/60 |
| ABI-compatible libinput | PASS; Xorg ABI 24.1 driver, mapped libinput 1.31.3; gpio-keys enumerated via XInput |
| Local authenticated X11 | PASS; authenticated xdpyinfo, unauthenticated client rejected, TCP 6000 listener absent |
| Private XKB bind mount | PASS; separate Xorg mount namespace, read-only /usr/bin bind only there |
| Short DPMS cycle | PASS; On -> Off (4 s) -> On; tegradc powerdown/unblank and pixel clock 148.5 MHz restored |
| OC alarms | Zero throughout transfer, temporary activation, greeter and DPMS cycle |

The greeter log includes a denied NvMap access warning (the dedicated greeter account has no privileged video group); its GTK UI proceeded and the greeter connected. No device permissions were broadened to remove that warning. The existing NVIDIA error-handler warning remains. Actual human login, a hardware Xfce session and USB keyboard/mouse interaction remain pending. This test verifies the hardware-backed display stack and greeter process, not optical output measured by an external instrument. The short no-alarm interval is encouraging but does not establish adequate supply under sustained GPU load.

The test ended with generation 7 again active (boot profile unchanged), no Xorg lock/socket or global XKB bind mount, system `running`, zero failed units, SSH/firewall/DHCP/USB gadget active, and 47 GiB free. At uptime 832 seconds there were still zero OC alarms during the boot and CPU/GPU were 35.5/33.5 C. The corrected optional desktop closure is retained by a dedicated GC root on the Nano, but is not the boot default.


## Keyboard-free hardware Xfce session — 2026-12-09

No USB keyboard or mouse was available. Rather than weaken the display-manager login or simulate a password, the already authenticated SSH user started a separate unprivileged, time-limited Xfce session on local Xorg :1/vt7 using the same desktop launcher, an ephemeral Xauthority file, a private D-Bus session and disposable home. LightDM remained stopped. The boot profile was unchanged, with timed rollback from the temporary desktop configuration.

The first hardware session started all four Xfce processes but the checker falsely rejected them: wrapped programs on real NixOS use basename argv[0], unlike the previous QEMU container test. The final checker identifies the actual /proc/PID/exe of processes belonging to the current user, accepting the exact Nix store executable or its wrapped counterpart, and requires a nonzero EWMH window-manager property. The corrected checker and optional system were rebuilt and the delta imported/closure verified.

The second trial passed:

| Check | Result |
|---|---|
| Xfce 4.20 session, Xfwm4, panel and desktop | All running as jetson; real Xfwm4 EWMH window-manager property |
| Physical HDMI and input enumeration | 1920x1080/60, gpio-keys via ABI-compatible libinput |
| GLX native window while Xfce runs | NVIDIA Tegra X1; GLX 1.4, direct OpenGL 4.6; zero back-buffer/window mismatches, 16,384 pixels |
| EGL/GLES native window while Xfce runs | NVIDIA Tegra X1; EGL 1.5/GLES 3.2; zero back-buffer/window mismatches, 16,384 pixels |
| Vulkan Xlib presentation | PASS, 60-frame demo on NVIDIA Tegra X1 |
| Local authentication | Unauthenticated client rejected; no TCP 6001 listener; private XKB namespace |
| Power | Zero OC alarms; 34 C CPU and 32 C GPU following rendering |

The bounded user service exited successfully. The isolated SSH-launched session logged keyring/sleep-inhibition and compositing-manager warnings; no privilege or device permissions were broadened, and compositor acceleration, session power policy and graphical PAM login are not established by this test. After stopping Xorg, all four desktop processes, X socket/lock and temporary authority/home files were gone. Generation 7 was restored, core services active, zero failed units, 47 GiB free. At 6,519 seconds of uptime there were zero OC events since boot. The final corrected candidate remains GC-rooted locally for the physical login and USB input tests.


## Main-module integration — 2026-12-09

The root flake now recognizes `som = "nano"` as Tegra210/SM 5.3 (distinct from Orin Nano), selects the exact R35.6.5 userspace and isolated CUDA 11.4 compiler backend through `lib.nixpkgsArgsFor`, and provides `hardware.nvidia-jetpack.nano.kernelBundle`, optional USB ECM, desktop and sensorless-camera options. The independently tested source recipes are shared, not duplicated. The legacy extlinux path uses the user's explicit APP PARTUUID; `nixosModules.nanoSDImage` exposes the legacy-compatible APP rootfs as `system.build.nanoRootfs` for the documented assembly workflow; the generic SD image is not suitable. The package selection does not enable global Nixpkgs CUDA support. Main-module UEFI/capsule updates, flashing/fusing outputs and inappropriate NVIDIA/OP-TEE/power services are excluded for Nano.

| Integration/evaluation check | Result |
|---|---|
| Main module native ARM64 base, desktop and sensorless CSI system builds | PASS, including the explicitly supplied checked kernel/TPG bundles |
| Root `checks.x86_64-linux.nanoModule` | Built; positive module selection, read-only Nixpkgs, opt-in USB/desktop/TPG and rootfs output; rejection of unsupported JP6/carrier/firmware update/global CUDA/missing TPG bundle |
| Root exports | All 27 Nano package derivation paths match the standalone image flake exactly |
| Standalone fallback | All three original image configurations still evaluate |
| Existing root configurations | Identical toplevel derivation paths before/after for Xavier NX JP5, Orin Nano JP5/6/7, Thor AGX and Orin AGX read-only Nixpkgs; no hardware tests on those other boards |
| Boot artifacts | Integrated base kernel, DTB, initrd and kernel-params exactly match generation 7; previously validated optional variants' kernel/DTB/initrd and selected executables match too |
| Legacy rootfs | 6.3 GiB APP ext4 image built, clean read-only e2fsck, stock-compatible features and absolute /boot/nixos/ paths in extlinux.conf |

Transferred a checked 13-path (3.3 MiB compressed) delta to the physical Nano and temporarily enabled the main-module base via `switch-to-configuration test`, with an automatic rollback timer and generation 7 still the boot default. SSH, legacy firewall, interface-local DHCP and USB gadget units were identical to generation 7. The following tests passed as the ordinary user: CUDA driver/runtime, nvcc-generated SM 5.3 kernel, cuBLAS/cuDNN, EGL headless, Vulkan compute and offscreen graphics; all four TensorRT FP32/FP16-enabled build/reload outputs; the full R35 VIC, H.264/H.265 NVDEC/NVENC and JPEG suite, including the exact target-version H.264 correction and SlowPreset inter-frame check. No overcurrent alarms occurred; the system was running with zero failed units before and after restoration of generation 7.

All three integrated closures are retained on the board by dedicated GC roots (base, desktop and TPG); the two optional integrated variants were imported as a 29-path (6.7 MiB compressed) delta and closure-verified, not activated or reboot-tested separately. The rootfs image passed read-only inspection on the host only. No SD reflash, firmware writes, boot-profile change or new power limit. At 8,064 seconds of barrel-powered uptime there were zero OC alarms and 47 GiB free on the card. Physical graphical login/USB input, real CSI sensors, HDMI audio, a conventional source-built kernel development package, general Nixpkgs CUDA support and a separate boot test of the integrated generation remain follow-on work.


## Integrated generation 11 boot acceptance — 2026-12-09

Registered the previously tested main-module base as NixOS generation 11, retaining generation 7 (and earlier entries) in extlinux. Backed up the prior extlinux configuration and verified the new default entry points at the integrated init, the generation-7 rollback entry still points at its original init, and kernel/DTB/initrd/boot parameters are unchanged. Rebooted through the existing stock boot chain; a new boot ID and matching `/run/booted-system`, `/run/current-system` and system profile confirmed a real boot of the integrated candidate. No SD reflash, QSPI writes or firmware changes.

On the actual fresh boot, Linux 5.10.216-tegra reported the original P3449/P3448 Tegra210 device, the system reached `running` and SSH/legacy firewall/interface-local DHCP/USB ECM all started automatically. Ten GPU, multimedia and display character nodes were automatically mode 0660/video and read/write-accessible to the existing non-root video-group user. HDMI framebuffer 1920x1080 at 60 Hz; thermal-fan-est mode enabled.

| Post-reboot hardware regression | Result |
|---|---|
| CUDA driver/runtime, native nvcc SM 5.3, cuBLAS/cuDNN | PASS |
| Headless EGL, Vulkan compute and 4,096-pixel graphics render | PASS |
| TensorRT FP32 and FP16-enabled engine build and reload | All four expected outputs PASS; worst scaled error 8.42e-7 |
| R35 VIC, H.264/H.265 NVDEC/NVENC, JPEG | All six PASS; verified H.264 High/SlowPreset inter-frame output |
| System health | Generation 11 default, zero failed units, 47 GiB free |
| Electrical status | Zero OC alarms at 343 s uptime; CPU/GPU 36/33.5 C after tests |

A private deployment flake locked to the published main-module implementation commit was evaluated from the host; all three base/desktop/TPG toplevel derivations exactly match the built/imported candidates. The root-only source directory was saved separately on the Nano with its existing authentication inputs and checksum-verified kernel/TPG bundles, preserving the prior standalone source. No private material is included in this repository. The optional integrated desktop and TPG closures remain staged, not separately reboot-tested on the integrated version. **Generation 11 is now the known-good headless default**; actual graphical user login, USB keyboard/mouse, real CSI sensors and HDMI audio remain separate milestones.


## Automatic pinned source-kernel build — 2026-12-09

The root module now resolves the pinned Tegra210 source kernel automatically when `nano.kernelBundle = null` (default). The known-good explicit bundle override is unchanged. `nano.kernelBuildPlatform` selects native ARM64 or an x86_64 cross-kernel build, independently of the native/emulated ARM64 userspace. The root flake exports `nano-kernel` and its separate `nano-tpg-module` output. The optional sensorless module is built against the very same prepared Kbuild/Module.symvers; a manually supplied TPG is rejected for the automatic source path to avoid combining incompatible builds. The original port lock is the single source of the fixed-output source hashes, so non-Nano evaluation does not need to fetch the large kernel trees.

The actual x86_64 Nix build compiled the pinned GCC 13.4.0 cross compiler, then built the ARM64 kernel/DTBs/modules in about 5 minutes of kernel build time. Independently re-fetched all three pinned archives under distinct fixed-output names; all lock hashes matched. Both source build outputs passed their SHA256 manifests. All 1,101 in-tree module paths match the previous board-validated bundle, and the [offline signature verifier](port/verify-kernel-signatures.py) confirmed every one is ARM64 and its detached PKCS#7 content signature verifies against the public certificate extracted from the new kernel Image. No private signing key is in either output. The matching separate TPG passed ARM64 ELF and exact kernel vermagic checks.

Both decompiled DTBs differ only in `nvidia,dtbbuildtime`, not hardware bindings, resource ranges, phandles or other properties. ARM64 Image size, header flags and load geometry are unchanged. All 11 Kconfig differences are compiler identification/auto-detection metadata (GCC plugin availability, all individual plugins disabled; CC linking detection and inactive debug-info option). Module signing and symbol versioning remain enabled. Bit-identical builds are not claimed because of generated signing metadata.

The source-based base/desktop/TPG NixOS systems built successfully. The old explicit-bundle base still evaluates to the exact generation-11 derivation, and the same six existing Xavier/Orin/Thor derivation regression checks passed. The extended root Nano evaluation check built, covering the source and override paths, native and cross source evaluation, matching TPG, and rejection of mismatched inputs. The new base's boot params, existing userspace acceptance executables and core service unit paths are identical to generation 11; only 8 new store paths are needed for its checked kernel/DTB/initrd and system delta. No live activation combines a new kernel's modules with the previously running kernel. Hardware boot acceptance is recorded separately below.


## Source-built generation 12 boot acceptance — 2026-12-09

Imported the eight-path source-built delta (92 MiB compressed), compared the device closure against the host, and registered generation 12 with `switch-to-configuration boot` only. The previous generation-11 kernel/modules were left live until reboot; both generation-11 and generation-7 extlinux fallback entries are preserved. A pre-reboot path-check false positive correctly triggered rollback to generation 11, then the literal path check passed and generation 12 was reselected. Verified the actual boot files for both default and fallback, including distinct source-built Image/initrd/DTB paths, before rebooting. No firmware, eFuse or SD layout writes.

A new boot ID, matching `/run/booted-system`, `/run/current-system` and profile, plus the actual `/proc/version` GCC 13.4.0 / GNU ld 2.46 Nix-built compiler identification confirmed the new kernel boot. System reached `running`, SSH/legacy firewall/DHCP/USB ECM active, nvgpu/nvmap/r8168/pwm_fan loaded automatically. No module signature-verification, unknown-symbol or symbol-version errors appeared in the kernel journal. The ten expected GPU/video/display nodes were accessible to the ordinary video-group user; framebuffer mode 1080p60 and thermal fan estimator enabled.

| Fresh source-kernel hardware regression | Result |
|---|---|
| CUDA driver/runtime, nvcc SM 5.3, cuBLAS/cuDNN | PASS |
| Headless EGL, Vulkan compute and offscreen 4,096-pixel render | PASS |
| TensorRT FP32 and FP16-enabled engine build/reload | All four expected outputs PASS; worst scaled error 8.42e-7 |
| R35 VIC, H.264/H.265 decode/encode, JPEG | All six PASS, H.264 validated High/SlowPreset inter-frame output |
| Final system health | Generation 12 default, zero failed units, 46 GiB free |
| OC alarms | Zero at 391 s uptime, CPU/GPU 36/33.5 C |

The complete 6.5 GiB source-built APP rootfs also built on the host; read-only e2fsck passed, legacy ext4 features were retained, and extlinux contains absolute source-kernel Image/initrd/DTB paths and the new init. No card was reflashed. The optional source-built desktop and matching-TGP variants were built/static-checked and imported as a 14-path, 910 KiB compressed delta, with exact device closure validation and separate GC roots. Those two variants have not been boot-tested on the source-built kernel.

A private deployment flake locked to the published source-build implementation commit reproduces all three built toplevel derivations **without any supplied kernel or TPG bundle directory**; its root-only copy on the Nano retains the existing authentication and previous explicit-bundle source. Native ARM64 kernel evaluation is supported but the full kernel source build was performed on x86_64. The host cross compiler, pinned sources, kernel/TPG, three system outputs and source-built rootfs image remain retained. **Generation 12 is now the stable source-built headless default.**


## Kbuild SDK and external-module acceptance — 2026-12-09

The source derivation now has an independent ABI output recording the exact
configuration, generated target headers and linker script from the real
kernel build, plus 18,692 symbol-version records and the Image SHA256.
The development derivation prepares the same patched source and builds
host-specific helpers, checks the compiler-only configuration differences,
then restores and checksums the original target ABI data. Neither output
contains the private kernel signing key.

- Rebuilt the source kernel with the same GCC 13.4.0 cross compiler. The
  configuration, both DTB byte hashes and all 1,101 in-tree module paths
  match generation 12. All module signatures verify against the new
  Image's embedded public certificate.
- Both the x86_64 and ARM64 SDKs built successfully; the latter was built
  using ARM64 user-mode emulation on x86. Their fixdep, modpost and
  genksyms ELF machine types match their respective build hosts. Both
  match every ABI snapshot hash.
- The same inert GPL external module built with both SDKs. Both artifacts
  are AArch64 ELF with exact vermagic `5.10.216-tegra SMP preempt mod_unload
  modversions aarch64`; all four imported symbol CRCs match each other
  and the actual kernel's Module.symvers.
- The native sample used the conventional NixOS
  `boot.kernelPackages.callPackage` and `boot.extraModulePackages`
  interfaces. The sample strips module debug sections (which otherwise
  reference SDK store paths), preserving relocation and symbol version
  information. The headless, desktop, sensorless and test runtime closures
  contain neither the SDK, ABI output nor GCC 13 wrapper.
- The Nano module evaluation check passed, the existing explicit-bundle
  base still evaluates to the exact generation-11 derivation, and all six
  previously checked Xavier/Orin/Thor toplevel derivations are unchanged.

Imported the eight-path new headless closure delta and the 18-path test,
desktop and sensorless delta. All four device closure manifests matched
the host, and the four results are retained with dedicated GC roots.
The matching optional desktop and TPG configurations were built and
closure-verified, not separately boot-tested at this revision.

For a genuine NixOS module lookup, installed the sample via
`boot.extraModulePackages` in generation 13 and selected it with a
boot-only switch, preserving generation 12 and the previous extlinux
fallbacks. A new boot ID and matching booted/current/profile paths
confirmed the test system. It reached `running` with zero failed units
and kernel taint 0. The ordinary `modinfo` resolved the packaged module in
the booted generation's tree. The module was not auto-loaded.
`modprobe nano_sdk_smoke` succeeded, exposed a read-only `sdk_marker=210`,
and `rmmod nano_sdk_smoke` succeeded. The journal recorded both init and
exit; the module was absent afterward. The unsigned out-of-tree module
produced the expected taint 12288 (O/E) under the existing non-enforcing
signature policy. No change was made to signing, symbol versioning,
thermal protection or power limits.

Booted the clean headless configuration as **generation 14** with a
different boot ID. Kernel taint returned to 0, the example module is
neither installed nor loaded, and no failed units or signature/symbol
diagnostic errors were present. All ten GPU, video and display device
nodes are accessible to the ordinary video-group user. Generation 13
remains a manual SDK-test generation and generation 12 remains a stable
source-built fallback. No firmware writes or SD reflash were performed.

The clean generation-14 regression also passed CUDA driver/runtime, nvcc
SM 5.3, cuBLAS/cuDNN, headless EGL, Vulkan compute and 4,096-pixel
offscreen rendering; all six VIC/H.264/H.265/JPEG cases; and all four
TensorRT FP32/FP16-enabled build/reload comparisons (worst scaled error
8.42e-7). Final state: `running`, zero failed units, taint 0, zero OC
alarms after 262 seconds of uptime, CPU/GPU 36.5/34.5 C, 46 GiB free.

## Standard Nixpkgs CUDA package scope — 2026-12-09

The Nano-only overlay constructs an ordinary CUDA 11.4.315 package scope
from the pinned Nixpkgs API, rather than exposing only the monolithic
vendor toolkit. Added the missing SM 5.3 Jetson capability to its database,
selected embedded linux-aarch64 redistributables, supplied GCC 11.5.0
with Nixpkgs' modern libstdc++ runtime, and described GCC 11's unsupported
strict-flex-array option to the compiler wrapper. No other hardening
options were disabled. All CUDA components use hash-pinned common
Jetson Debian payloads. The previously validated cuDNN and TensorRT board
packages remain available, and no kernel or firmware change is involved.

CMake's standard CUDA discovery works using the Nixpkgs setup hooks and
versioned `find_package(CUDAToolkit 11.4 REQUIRED)`. The host's temporary
ARM64 emulation required argv[0] preservation (binfmt PF) for its
unmodified NVIDIA compiler identification and Python wrappers; no
production toolkit version test was bypassed.

- The **unmodified Nixpkgs SAXPY** package built with CUDA 11.4.315 and
  GCC 11.5.0. cuobjdump reports one SM 5.3 cubin. Its actual driver and
  runtime both report 11040 and the device result has zero numerical error.
- An independent CMake consumer built against the split components and
  passed all seven device computations: cuBLAS SAXPY, cuFFT impulse
  transform, cuRAND uniform values, cuSOLVER Cholesky, cuSPARSE SpMV,
  NPP addition, and NVRTC compute_53 PTX compilation/driver execution.
- Neither compiled application's runtime closure contains NVCC, GCC 11's
  wrapper, the merged toolkit or the original monolithic CUDA toolkit.
  On-device ldd confirms the real driver from /run/opengl-driver/lib
  and each split library, with no stub or unresolved library. Both
  applications ran as the ordinary video-group user with LD_LIBRARY_PATH,
  CUDA_HOME and CUDA_PATH unset.
- The Nano evaluation check passed, including mutable/read-only opt-in
  CUDA package sets and rejection of invalid configurations. The default
  headless system and the opt-in configuration without additional
  packages evaluate to the exact generation-14 derivation. The six
  existing Xavier/Orin/Thor toplevel regression derivations are unchanged.
  A separate opt-in configuration with the two applications built;
  all boot parameters, kernel and module paths match generation 14.
  Imported and closure-verified its 25-path delta (14 runtime components
  and 11 system/application paths); ran both applications from its
  system path without activating it. Generation 14 remains the default.


The merged toolkit also built the pinned, **unmodified Nixpkgs PyCUDA
2026.1** package against CUDA 11.4.315. Its Python 3.13 environment
imported the actual driver, detected Tegra X1 SM 5.3 and CUDA 11.4,
compiled a small device kernel via NVCC and PyCUDA SourceModule
(`compute_53` / `sm_53`), and produced exactly the expected 32-element
NumPy result. The final test wrapper and its Python/toolkit closure
were imported and closure-verified separately; they are not part of the
default system. This verifies both splayed CMake consumers and a
legacy merged-toolkit consumer, not arbitrary modern CUDA applications.

Final state unchanged: generation 14, system running, zero failed units,
taint 0, zero OC alarms, CPU/GPU 35/33.5 C and 44 GiB free. The optional
application config and PyCUDA checker are retained with dedicated GC
roots. No reboot, kernel changes, firmware writes or power-limit changes
were performed.


## Optional CUDA framework compatibility (2026-12-09)

OpenCV 4.13.0 was built using the pinned Nixpkgs package and the
Nano CUDA 11.4 scope, with only core, cudev and cudaarithm enabled.
Both the OpenCV and legacy ONNX Runtime builds exposed a CUDA 11.4
NVCC parser error with GCC 11.5's std::function declarations. A
separate, package-local GCC 10.5 compiler from the same pinned
historical Nixpkgs input passed the isolated CUDA/std::function
compiler probe. The standard Nano GCC 11 CUDA scope is unchanged.

OpenCV's initial device probe required an explicit driver search
path because the CUDA runtime is statically linked into the shared
library. The corrected package includes the normal NixOS driver
RUNPATH on the shared libraries and redirects its CMake and
pkg-config metadata to the corrected outputs. An independent
standard CMake consumer builds and dynamically links the corrected
libraries. With LD_LIBRARY_PATH, CUDA_HOME and CUDA_PATH unset,
the on-device checker reported OpenCV 4.13.0, NVIDIA Tegra X1,
SM 5.3, OPENCV_CUDA_ADD=PASS and OPENCV_CUDA_GEMM=PASS. The
imported runtime closure was verified and contains no host compiler
or CUDA compiler/toolkit.

The current ONNX Runtime CUDA package requires newer dependencies,
so a separate source-pinned 1.12.1 C++ package is provided for the
CUDA 11.4/cuDNN 8 stack. The CUDA provider and C++ shared library compiled from source.
The separate checker generated a single-node Add model (IR 8,
opset 13) and reported ONNX_ARITHMETIC=PASS and
ONNX_CUDA_PROVIDER=PASS on the physical Nano. The profile
confirmed CUDAExecutionProvider assignment for the actual Add
node, not a CPU fallback; LD_LIBRARY_PATH, CUDA_HOME and CUDA_PATH
were unset. The provider resolves the pinned split CUDA libraries
and cuDNN 8.6 with no stubs or missing libraries. The existing
cuDNN package brings in the original merged toolkit and GCC 11
wrapper, already present on the device; the new closure adds only
the ONNX Runtime library and its checker. These optional variants
do not override global framework or compiler versions.

The Nano module evaluation check and all six existing Xavier,
Orin and Thor baseline evaluations pass; the headless generation-14
derivation is unchanged. Both acceptance closures are imported,
closure-verified and retained with dedicated GC roots, without
activating or rebooting the system. Final health: generation 14,
running, zero failed units, taint 0, zero OC alarms this boot,
CPU/GPU 36.5/33.5 C and 43 GiB free.


## Native Wayland milestone (2026-12-09)

The source-built generation-14 kernel contains the signed
tegra-udrm module but its reference DTB disables the required
platform node. The new optional `nano.wayland.enable` module
applies a NixOS DT overlay and the module's `modeset=1` option.
Sorted decompilations of the exact base/test DTBs differ by
only the node's disabled-to-okay status; the kernel image and
module bundle are byte-identical. Extracted initrd file hashes
and symlinks differ only in the modprobe configuration. The
explicitly approved generation 15 booted with /dev/dri/card0
and renderD128, taint 0, zero failed units and no OC alarms.

The R35.6.5 Wayland/GBM external platforms, vendor Weston 6.0.1
and NVDC DRM userspace shim were built from hash-pinned
matching NVIDIA Debian sources. Initial Weston startup failed
the DRM master check. A local DRM API comparison and file-open
trace showed the shim dynamically opens generic libdrm as
libdrm.so.2.4.0, whereas the pinned Nixpkgs libdrm has a newer
versioned filename. A private compatibility symlink resolves
the underlying library; ordinary system libdrm remains intact.

The corrected compositor ran against the actual DRM bridge
and connected HDMI-A-1, reporting 1920x1080 at 60 Hz as
the active/preferred mode. A native xdg-shell client built
against ordinary Wayland and EGL/GLES2 headers reported
EGL_VENDOR=NVIDIA EGL=1.5, GL_RENDERER=NVIDIA Tegra X1,
WAYLAND_EGL_READBACK=PASS and WAYLAND_FRAME_CALLBACK=PASS.
The final tools also restored the original console VT via
the transient service's stop hook. Existing CUDA, headless
EGL and Vulkan render tests passed with UDRM enabled. The
corrected userspace-only generation 16 has exactly the same
kernel, initrd, DTB and modules as generation 15; activated
and made the boot default with explicit user approval, no
additional reboot. Generation 14 is preserved in extlinux.

The EGL Wayland result is bounded: a native Vulkan Wayland
cube trial failed despite the advertised surface extension.
The vendor compositor also sometimes aborts during shutdown
with a pending page flip, including after successful EGL
presentation. Console restoration and repeated EGL rendering
still passed; only the transient failed unit needed resetting,
with the running system recovered to zero failed units and
taint 0. The default headless configuration is unchanged.
The optional compositor is not a production desktop; it is
not auto-started, and rootless graphical login, physical
input, GBM scanout and modern compositor support are pending.


## Packaged Python binding compatibility (2026-12-09)

The standard pinned NumPy 1.26.4 Python 3.12 source build
passed 32,808 tests under ARM user-mode emulation but failed
the ARM CPU-feature test and two float32 Cholesky cases.
The optional binding environment uses a separate NumPy
derivation without that emulated test phase. The dedicated
native checker ran those exact three upstream tests against
the physical Cortex-A57 CPU, all passing. This does not
claim the entire NumPy suite was run natively.

The OpenCV 4.13.0 source package compiled core, cudev,
cudaarithm and python3 with the isolated GCC 10 CUDA scope.
The upstream cv2 module imports under Python 3.12.13, and
OpenCV shared libraries carry the usual driver RUNPATH for
statically linked CUDART. Hardware tests reported
CV2_CUDA_ADD=PASS and CV2_CUDA_GEMM=PASS. The full upstream
typing stub generator warns about absent modules in the
numeric subset; runtime bindings are unaffected.

The ONNX Runtime 1.12.1 upstream pybind11 extension and
CUDA provider built with pybind11 2.13.6 from the existing
historical Nixpkgs pin, Python 3.12 and NumPy 1.26.4. Its
standalone check reported ORT_PYTHON_ADD=PASS and
ORT_PYTHON_CUDA_PROVIDER=PASS. The independent protocol
profile confirms actual CUDA assignment of the Add operator.
Both tests passed again in one common Python interpreter,
with FRAMEWORK_PYTHON_COMBINED=PASS. All ran without custom
CUDA/library-path variables. On-device ldd resolves the real
CUDA and cuDNN libraries without missing dependencies or
stubs; the ONNX Python provider retains the pinned merged
toolkit and GCC 10 closure. These are explicit optional
Python packages, not global framework overrides.

The acceptance closures were imported, closure-verified
and retained with dedicated GC roots, without a further
system activation or reboot. The Nano module evaluation
check, the original headless generation-14 derivation and
the six existing Xavier/Orin/Thor evaluations are unchanged.
Final board state: generation 16 active/default, running,
zero failed units, taint 0, zero OC alarms, CPU/GPU
33.5/31.5 C, 43 GiB free. Generation 14 remains the known-good
headless rollback.


## Reproducible source-built full installer (2026-12-10)

The main flake's private `nano-b01` installer template requires only
the user's local SSH public key, unique password hash and separately
obtained reference boot archive. The source kernel is an automatic
pinned build input; no copied kernel bundle or host-specific path is
required. Its full variant selects the previously tested UDRM/Wayland
configuration and optional arithmetic, graphics, multimedia and
Python acceptance packages. The headless base remains unchanged.

The optional `nanoSDCardImage` Nix derivation verifies the fixed
compressed reference archive hash, extracts its stock boot partitions,
and creates a regular GPT image with a new legacy-compatible APP
filesystem. Both the compact image (12.06 GB) and exact-capacity
62,277,025,792-byte card image built successfully. The full APP
filesystem is about 9.90 GB; all 923 expected Nix closure paths and
the registration bytes match, and the kernel, initrd and selected
B01 DTB match the NixOS system's exact boot files. All 13 stock boot
partition bytes and GUIDs, APP start/GUID, GPT consistency, and rootfs
bytes are verified. A JSON manifest records these hashes and complete
image length/SHA-256. No device writes occur during the build. The
rootfs creator also normalizes timestamps and directory hash seed
while retaining the established legacy ext4 feature set.

The synthetic CI check built two byte-identical regular disk images
from the same rootfs and template and correctly rejected existing
output paths, dangling symlinks, insufficient capacity, mismatched
closure/registration and a wrong stock APP GUID. It needs neither
a Nano nor proprietary firmware. The Nano evaluation check passed,
the original headless system derivation is unchanged, and all six
Xavier/Orin/Thor regression evaluations are unchanged.

The new `nano-acceptance --full` sequential runner passed all 17
tests on the original generation-16 system, including native CUDA
compiler/NVRTC, cuBLAS/cuDNN/TensorRT, EGL/Vulkan, standard CUDA
scope, synthetic video, PyCUDA, C++ framework checks, the three
native NumPy cases and combined Python framework execution.
Preflight and postflight system checks passed. The suite requires
an ordinary video-group user and never starts a compositor or
requires root, firmware or boot changes.

Build outputs include private local credentials and are not
distributed publicly. The separate hardware test follows.

### Fresh full-profile SD boot and hardware acceptance

The exact-capacity 62,277,025,792-byte image built from published
source revision `aca611e77f7526fd7f7dcb2a7921e486ca8109f3` was
written directly to the original, explicitly identified SD card.
The source image had passed independent SHA-256 verification;
the complete write finished successfully with a final device
flush. A separate full-device readback was not performed. Stock
QSPI/firmware settings were left untouched.

On first boot, the stock legacy boot chain started the source-built
Linux 5.10.216-tegra system and USB ECM/key-only SSH worked without
manual target configuration. The current and booted system matched
the image manifest; the NixOS system profile was generation 1,
with 923 closure paths, the expected 121,606,111-sector APP
partition, and approximately 47 GiB free. All three installed
boot files (kernel, initrd, selected B01 DTB) matched the manifest
SHA-256 values.

| Fresh-install check | Result |
|---|---|
| CUDA driver, native compiler, NVRTC and math libraries | PASS (4/4) |
| Inference SDK and TensorRT | PASS (2/2) |
| Headless EGL, Vulkan compute and Vulkan rendering | PASS (3/3) |
| Standard CUDA SAXPY and package scope | PASS (2/2) |
| Synthetic VIC/NVDEC/NVENC/JPEG video | PASS |
| PyCUDA, C++ OpenCV and C++ ONNX Runtime | PASS (3/3) |
| Native NumPy and combined Python framework execution | PASS (2/2) |
| System preflight and postflight | PASS |

`nano-acceptance --full` reported `passed=17 failed=0` and exited
zero. The board remained `running` with zero failed units, kernel
taint 0, and zero logged OC alarms this boot. Final CPU/GPU
temperatures were approximately 30/27.5 °C on barrel power.
The full profile includes the opt-in Wayland tools; this particular
fresh-install test did not start a compositor or exercise physical
input, display presentation or a CSI sensor. The earlier standalone
peripheral tests remain separate evidence. The fresh generation 1
replaces the earlier installation, rather than depending on its
previous NixOS generations.
