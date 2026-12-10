# Original Jetson Nano B01 private installer

This is a template for **P3450 B01 / Tegra210 / P3448-0000**, not Orin.
The stock legacy R32 boot firmware must already be present. The source
port is experimental; review the Nano hardware validation and limitations
in the fork before use. This does not flash firmware or write a device.

Provide your own `nano-port.pub` SSH public key and a fresh unique
`console-password.hash` (e.g. from `mkpasswd -m yescrypt`). The SSH
private key must remain elsewhere. Configured images contain the local
password hash; never share them or upload them to a public binary cache.
The template excludes these files from Git. Use an absolute `path:` flake
URL so the intentionally ignored local files are included at build time.

Obtain the separately licensed reference
[nano26-2026.12.img.xz](https://github.com/igsova/jetson-nano-ubuntu-26/releases/tag/nano26-2026.12)
from its author, check its license and verify this SHA-256 before use:

```
14ccafbca2a621aa3638c3794bcc79e02981061b6794b4ffa33aa9cbe3ca47a8
```

Place the compressed archive here, then lock inputs (the lock pins the fork
and its dependent Nixpkgs revisions). The build requires ARM64 userspace
capacity or ARM64 user-mode emulation, plus x86_64 kernel cross-build and
image assembly capacity.

```sh
nix flake lock "path:$PWD"
nix build "path:$PWD#nixosConfigurations.nano-b01-full.config.system.build.nanoSDCardImage" -L
```

The resulting directory contains `nano-b01-nixos.img`, `manifest.json`
and `validation.log`. It preserves all 13 stock boot partitions,
replaces the APP filesystem and verifies the actual system closure,
registration and boot file hashes. It never opens a block device.
For a full-size card image, specify its exact capacity in bytes in
configuration.nix before building; the default compact image leaves
2 GiB beyond the rootfs and does not expand the partition table to
an arbitrary card size automatically.

The base configuration is `nano-b01` (headless). The full profile adds
the opt-in UDRM/Wayland generation and packaged numerical acceptance
suite, including the isolated Python 3.12 framework environment. The
compositor is not started at boot. After safely booting on appropriate
hardware, log in as `jetson` and run `nano-acceptance --full`; use
`nano-python` for the packaged Python environment. The ordinary user
must have the video group. See the main Nano port documentation for
manual and peripheral-dependent tests, rollback and power requirements.
