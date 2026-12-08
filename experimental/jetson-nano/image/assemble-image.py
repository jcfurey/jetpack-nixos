#!/usr/bin/env python3
"""Create a regular image file from a validated NixOS ext4 and B01 boot template.
Never reads or writes a block device. The template's old APP (Ubuntu) is not
copied. The first 14 MiB and all 13 vendor partitions are preserved; the GPT
is recreated with the original APP GUID and a new end sector.
"""
import hashlib
import json
import os
import pathlib
import stat
import subprocess
import sys

SECTOR = 512
APP_START = 28672
APP_GUID = "409DA956-D31E-4EF8-BC96-64D6D61C991A"
BOOT_NAMES = ["TBC", "RP1", "EBT", "WB0", "BPF", "BPF-DTB", "FX", "TOS", "DTB", "LNX", "EKS", "BMP", "RP4"]
EXT4_FEATURES = set("has_journal ext_attr resize_inode dir_index filetype extent flex_bg sparse_super large_file huge_file uninit_bg dir_nlink extra_isize".split())


def run(*args, capture=False):
    return subprocess.run(args, check=True, text=True, stdout=subprocess.PIPE if capture else None).stdout


def table(path):
    return json.loads(run("sfdisk", "-J", str(path), capture=True))["partitiontable"]


def regular(path):
    p = pathlib.Path(path).resolve(strict=True)
    if not stat.S_ISREG(p.stat().st_mode):
        raise ValueError(f"not a regular file: {p}")
    return p


def hash_region(path, start, length):
    digest = hashlib.sha256()
    with path.open("rb") as f:
        f.seek(start)
        while length:
            data = f.read(min(length, 1 << 20))
            if not data:
                raise ValueError("unexpected end of image")
            digest.update(data)
            length -= len(data)
    return digest.hexdigest()


def verify_rootfs(root):
    run("e2fsck", "-fn", str(root))
    text = run("dumpe2fs", "-h", str(root), capture=True)
    features = next(x.split(":", 1)[1].split() for x in text.splitlines() if x.startswith("Filesystem features:"))
    if set(features) != EXT4_FEATURES:
        raise ValueError(f"rootfs ext4 features differ from tested U-Boot: {features}")
    assert "NIXOS_SD" in next(x for x in text.splitlines() if x.startswith("Filesystem volume name:"))
    menu = run("debugfs", "-R", "cat /boot/extlinux/extlinux.conf", str(root), capture=True)
    print(menu)
    assert "DEFAULT nixos-default" in menu and "${cbootargs}" in menu
    assert f"root=PARTUUID={APP_GUID.lower()}" in menu
    for label in ("LINUX", "INITRD", "FDT"):
        path = next(x.split(None, 1)[1] for x in menu.splitlines() if x.strip().startswith(label + " "))
        assert path.startswith("/boot/")
        assert "Inode:" in run("debugfs", "-R", f"stat {path}", str(root), capture=True)
    assert "tegra210-p3448-0000-p3449-0000-b00-r35.dtb" in menu
    init = next(word[5:] for word in menu.split() if word.startswith("init=/nix/store/"))
    assert "Inode:" in run("debugfs", "-R", f"stat {init}", str(root), capture=True)
    assert "Inode:" in run("debugfs", "-R", "stat /nix-path-registration", str(root), capture=True)


def main():
    if len(sys.argv) not in (4, 5):
        raise SystemExit("Usage: assemble-image.py TEMPLATE.img ROOTFS.ext4 NEW_IMAGE.img [DISK_BYTES]")
    template, root = map(regular, sys.argv[1:3])
    output = pathlib.Path(sys.argv[3]).resolve()
    if output.exists():
        raise ValueError("refusing to overwrite output")
    t = table(template)
    assert t["label"] == "gpt" and t["sectorsize"] == SECTOR
    parts = t["partitions"]
    assert len(parts) == 14 and parts[0]["name"] == "APP"
    assert parts[0]["start"] == APP_START and parts[0]["uuid"] == APP_GUID
    assert [p["name"] for p in parts[1:]] == BOOT_NAMES
    assert all(p["start"] + p["size"] <= APP_START for p in parts[1:])
    verify_rootfs(root)
    size = root.stat().st_size
    assert size % SECTOR == 0
    # A valid 4 GiB-or-larger APP with the backup GPT just after it; the card
    # can be expanded separately with the partition start/GUID unchanged.
    app_sectors = max(4 * 1024**3, size + 128 * 1024**2) // SECTOR
    if len(sys.argv) == 5:
        disk_bytes = int(sys.argv[4])
        assert disk_bytes % SECTOR == 0
        sectors = disk_bytes // SECTOR
        app_sectors = sectors - 34 - APP_START + 1
        assert app_sectors * SECTOR >= size + 128 * 1024**2
    else:
        sectors = APP_START + app_sectors + 33
    app_end = APP_START + app_sectors - 1
    with output.open("xb") as f, template.open("rb") as src:
        f.write(src.read(APP_START * SECTOR))
        f.truncate(sectors * SECTOR)
    run("sgdisk", "-e", "-d", "1", "-n", f"1:{APP_START}:{app_end}", "-t", "1:8300", "-c", "1:APP", "-u", f"1:{APP_GUID}", str(output))
    run("dd", f"if={root}", f"of={output}", "bs=1M", f"seek={APP_START * SECTOR // (1 << 20)}", "conv=notrunc,sparse", "status=none")
    # The root filesystem can subsequently be enlarged into the APP partition.
    nt = table(output)
    assert nt["partitions"][0]["start"] == APP_START and nt["partitions"][0]["uuid"] == APP_GUID
    assert nt["partitions"][0]["size"] == app_sectors
    for p, q in zip(parts[1:], nt["partitions"][1:]):
        for k in ("start", "size", "uuid", "type", "name"):
            assert p[k] == q[k], (p, q, k)
        assert hash_region(template, p["start"] * SECTOR, p["size"] * SECTOR) == hash_region(output, p["start"] * SECTOR, p["size"] * SECTOR)
    assert hash_region(root, 0, size) == hash_region(output, APP_START * SECTOR, size)
    run("sgdisk", "-v", str(output))
    print(f"PASS: image {output}, preserved all 13 boot partitions, verified rootfs bytes, {output.stat().st_size} bytes")


if __name__ == "__main__":
    main()
