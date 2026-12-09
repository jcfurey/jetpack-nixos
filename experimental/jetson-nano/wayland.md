# Experimental original Nano Wayland compositor

The original Nano's downstream Tegra210 display controller is not the
modern Orin DRM/KMS backend. The pinned 5.10.216 kernel already builds
`tegra-udrm` (user-mode DRM bridge), but the reference board DTB disables
its platform node. The opt-in Nano overlay enables only that node and
sets the matching module's `modeset=1` parameter. It does not change
kernel source, power limits, firmware, or the default headless board.

This uses NVIDIA's R35.6.5 Weston 6.0.1 compositor and EGLDevice/EGLStream
output path, pinned by hashes from the same R35.6.5 repository used for
the validated graphics driver. See NVIDIA's
[R35 Weston documentation](https://docs.nvidia.com/jetson/archives/r35.6.4/DeveloperGuide/SD/WindowingSystems/WestonWayland.html).
The packaged vendor Wayland and GBM external platforms are optional.
The vendor NVDC DRM shim must be able to open generic libdrm under
its historical `libdrm.so.2.4.0` filename; it is provided via a
compatibility symlink to the pinned Nixpkgs libdrm. The shim's search
path is scoped to the compositor and test client, not globally
installed as a replacement for ordinary libdrm.

## Configuration

In the main original Nano module, enable:

```nix
hardware.nvidia-jetpack.nano.wayland.enable = true;
```

This is a separate bootable NixOS configuration because of the DT
overlay. Keep a known-good rollback generation and reboot into the
opt-in configuration only after checking the new boot files. The
compositor is not started automatically; the experimental tools are
then available in the system path.

With HDMI attached, no other local graphical session running, and
adequate power, start a bounded private compositor:

```sh
sudo nano-wayland-start
sudo nano-wayland-check
sudo systemctl stop nano-wayland-local.service
```

The transient service uses a private root-owned Wayland socket,
a three-minute runtime cap, no automatic restart, service-local
read-only mappings for hardcoded Weston module and data locations,
and restoration of the original text-console VT on exit. It does
not install setuid launchers or change global library search paths.
The acceptance client is deliberately a small synthetic colored EGL
window: it checks the NVIDIA vendor and Tegra GPU renderer, verifies
the framebuffer pixel readback and waits for a real Wayland frame
callback. It also enumerates the compositor's output mode.

The original Nano's physical HDMI output, 1080p60 Weston
compositing, EGL 1.5, GPU readback, and Wayland presentation have
been exercised on hardware. This is a bounded compatibility test
of the vendor Weston stack, not qualification of a full modern
desktop compositor, rootless login, Xwayland, GBM scanout,
physical USB input. The driver advertises Vulkan Wayland WSI, but
the native Vulkan cube trial failed; it is not supported by this
acceptance result. Vendor Weston sometimes aborts during shutdown
when a page flip is pending, even after successful EGL presentation.
The bounded service restores the original VT in either case; a failed
transient unit may need to be reset before restarting. No kernel taint
or persistent display failure was observed. Weston 6 and the vendor
driver are legacy software; do not use this root test service as a
general multi-user production desktop.
