#!/usr/bin/env python3
"""Assemble and validate a regular-file Nano B01 SD image.

The original APP filesystem is never copied. No block device is accepted,
and an existing output (including a symlink) is never overwritten.
"""
import argparse
import hashlib
import json
import pathlib
import stat
import subprocess
import tempfile

SECTOR = 512
APP_START = 28672
APP_GUID = "409DA956-D31E-4EF8-BC96-64D6D61C991A"
APP_TYPE = "0FC63DAF-8483-4772-8E79-3D69D8477DE4"
BOOT_NAMES = ["TBC", "RP1", "EBT", "WB0", "BPF", "BPF-DTB", "FX", "TOS", "DTB", "LNX", "EKS", "BMP", "RP4"]
EXT4_FEATURES = set("has_journal ext_attr resize_inode dir_index filetype extent flex_bg sparse_super large_file huge_file uninit_bg dir_nlink extra_isize".split())
DTB = "tegra210-p3448-0000-p3449-0000-b00-r35.dtb"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def run(*args, capture=False):
    return subprocess.run(args, check=True, text=True, stdout=subprocess.PIPE if capture else None).stdout


def table(path):
    return json.loads(run("sfdisk", "-J", str(path), capture=True))["partitiontable"]


def regular(path):
    p = pathlib.Path(path).resolve(strict=True)
    require(stat.S_ISREG(p.stat().st_mode), f"not a regular file: {p}")
    return p


def new_path(path):
    p = pathlib.Path(path).absolute()
    require(not p.exists() and not p.is_symlink(), f"refusing to overwrite {p}")
    require(p.parent.is_dir(), f"missing output directory: {p.parent}")
    return p


def hash_region(path, start=0, length=None):
    if length is None:
        length = path.stat().st_size - start
    digest = hashlib.sha256()
    with path.open("rb") as f:
        f.seek(start)
        while length:
            data = f.read(min(length, 4 << 20))
            require(bool(data), f"unexpected end of {path}")
            digest.update(data)
            length -= len(data)
    return digest.hexdigest()


def debug(root, command):
    return run("debugfs", "-R", command, str(root), capture=True)


def verify_rootfs(root, store_paths=None, registration=None, system=None):
    run("e2fsck", "-fn", str(root))
    text = run("dumpe2fs", "-h", str(root), capture=True)
    features = next(x.split(":", 1)[1].split() for x in text.splitlines() if x.startswith("Filesystem features:"))
    require(set(features) == EXT4_FEATURES, f"rootfs ext4 features differ from tested U-Boot: {features}")
    label = next(x.split(":", 1)[1].strip() for x in text.splitlines() if x.startswith("Filesystem volume name:"))
    require(label == "NIXOS_SD", f"unexpected label: {label}")
    menu = debug(root, "cat /boot/extlinux/extlinux.conf")
    require("DEFAULT nixos-default" in menu and "${cbootargs}" in menu, "missing legacy extlinux default/cbootargs")
    require(f"root=PARTUUID={APP_GUID.lower()}" in menu, "wrong APP PARTUUID in boot entry")
    boot_files = {}
    for kind in ("LINUX", "INITRD", "FDT"):
        path = next((x.split(None, 1)[1] for x in menu.splitlines() if x.strip().startswith(kind + " ")), None)
        require(path is not None and path.startswith("/boot/") and " " not in path and ".." not in pathlib.PurePosixPath(path).parts,
                f"invalid {kind} path in extlinux")
        require("Inode:" in debug(root, f"stat {path}"), f"missing {kind}: {path}")
        boot_files[kind] = path
    require(boot_files["FDT"].endswith("/" + DTB), "wrong B01 DTB")
    init = next((word[5:] for word in menu.split() if word.startswith("init=/nix/store/")), None)
    require(init is not None and "Inode:" in debug(root, f"stat {init}"), "missing system init")
    require("Inode:" in debug(root, "stat /nix-path-registration"), "missing Nix registration")
    report = {"system_init": init, "boot_files": boot_files, "ext4_features": sorted(features), "volume_label": label}
    if store_paths is not None:
        expected = {line.strip() for line in regular(store_paths).read_text().splitlines() if line.strip()}
        require(all(p.startswith("/nix/store/") and "/" not in p.removeprefix("/nix/store/") for p in expected),
                "invalid expected closure path")
        actual = set()
        for line in debug(root, "ls -p /nix/store").splitlines():
            if line.startswith("/"):
                fields = line.split("/")
                if len(fields) >= 7 and fields[5] not in (".", ".."):
                    actual.add("/nix/store/" + fields[5])
        require(actual == expected, f"rootfs closure mismatch: {len(expected - actual)} missing, {len(actual - expected)} unexpected")
        report["store_paths"] = len(actual)
    with tempfile.TemporaryDirectory(prefix="nano-image-check-") as d:
        d = pathlib.Path(d)
        if registration is not None:
            dest = d / "registration"
            debug(root, f"dump /nix-path-registration {dest}")
            require(dest.is_file() and hash_region(dest) == hash_region(regular(registration)), "Nix registration differs from closure")
            report["registration_sha256"] = hash_region(dest)
        if system is not None:
            system = pathlib.Path(system)
            require(init == str(system / "init"), "extlinux selects a different system")
            expected_boot = {"LINUX": system / "kernel", "INITRD": system / "initrd", "FDT": system / "dtbs" / DTB}
            hashes = {}
            for kind, path in boot_files.items():
                dest = d / kind
                debug(root, f"dump {path} {dest}")
                require(dest.is_file() and hash_region(dest) == hash_region(regular(expected_boot[kind])),
                        f"{kind} bytes differ from the system closure")
                hashes[kind] = hash_region(dest)
            report["boot_sha256"] = hashes
    print("ROOTFS_VALIDATION=PASS", json.dumps(report, sort_keys=True))
    return report


def validate_template(t, template):
    require(t["label"] == "gpt" and t["sectorsize"] == SECTOR, "template must have a 512-byte-sector GPT")
    parts = t["partitions"]
    require(len(parts) == 14 and parts[0]["name"] == "APP", "incorrect Nano partition count/order")
    require(parts[0]["start"] == APP_START and parts[0]["uuid"].upper() == APP_GUID
            and parts[0]["type"].upper() == APP_TYPE, "unexpected stock APP start/GUID/type")
    require([p["name"] for p in parts[1:]] == BOOT_NAMES, "incorrect stock boot partition names/order")
    ordered = sorted(parts[1:], key=lambda p: p["start"])
    previous_end = 34
    for p in ordered:
        require(p["size"] > 0 and previous_end <= p["start"] and p["start"] + p["size"] <= APP_START,
                f"invalid or overlapping boot partition {p['name']}")
        previous_end = p["start"] + p["size"]
    require(template.stat().st_size % SECTOR == 0 and
            (parts[0]["start"] + parts[0]["size"]) * SECTOR <= template.stat().st_size,
            "template is truncated or unaligned")
    run("sgdisk", "-v", str(template))
    return parts


def assemble(args):
    template, root = map(regular, (args.template, args.rootfs))
    output = new_path(args.output)
    manifest = new_path(args.manifest) if args.manifest else None
    require(manifest != output, "manifest and image must be distinct files")
    require(args.reserve_mib >= 128, "at least 128 MiB APP headroom required")
    t = table(template)
    parts = validate_template(t, template)
    report = verify_rootfs(root, args.store_paths, args.registration, args.system)
    size = root.stat().st_size
    require(size % SECTOR == 0, "root filesystem must have whole sectors")
    minimum_app = size + args.reserve_mib * (1 << 20)
    app_sectors = max(4 * 1024**3, minimum_app) // SECTOR
    if args.disk_bytes is not None:
        require(args.disk_bytes % SECTOR == 0 and args.disk_bytes > 0, "disk capacity must be sector-aligned")
        sectors = args.disk_bytes // SECTOR
        app_sectors = sectors - APP_START - 33
        require(app_sectors * SECTOR >= minimum_app, "target card is too small for rootfs and reserve")
    else:
        sectors = APP_START + app_sectors + 33
    app_end = APP_START + app_sectors - 1
    # This is a new regular file; there is no old APP data in the new image.
    with output.open("xb") as f, template.open("rb") as src:
        prefix = src.read(APP_START * SECTOR)
        require(len(prefix) == APP_START * SECTOR, "short template prefix")
        f.write(prefix)
        f.truncate(sectors * SECTOR)
    run("sgdisk", "-e", "-d", "1", "-n", f"1:{APP_START}:{app_end}", "-t", "1:8300",
        "-c", "1:APP", "-u", f"1:{APP_GUID}", str(output))
    run("dd", f"if={root}", f"of={output}", "bs=1M", f"seek={APP_START * SECTOR // (1 << 20)}",
        "conv=notrunc,sparse", "status=none")
    nt = table(output)
    require(nt["id"] == t["id"], "disk GUID changed")
    require(len(nt["partitions"]) == 14, "output partition count changed")
    app = nt["partitions"][0]
    require(app["start"] == APP_START and app["uuid"].upper() == APP_GUID and app["type"].upper() == APP_TYPE
            and app["size"] == app_sectors and app["name"] == "APP", "output APP geometry/type/GUID changed")
    boot_hashes = {}
    for p, q in zip(parts[1:], nt["partitions"][1:]):
        for key in ("start", "size", "uuid", "type", "name", "attrs"):
            require(p.get(key) == q.get(key), f"boot partition {p['name']} changed: {key}")
        expected_hash = hash_region(template, p["start"] * SECTOR, p["size"] * SECTOR)
        require(expected_hash == hash_region(output, p["start"] * SECTOR, p["size"] * SECTOR),
                f"boot partition bytes changed: {p['name']}")
        boot_hashes[p["name"]] = expected_hash
    root_hash = hash_region(root)
    require(root_hash == hash_region(output, APP_START * SECTOR, size), "APP bytes do not match rootfs")
    require(output.stat().st_size == sectors * SECTOR, "wrong image length")
    run("sgdisk", "-v", str(output))
    report.update({
        "format_version": 1, "image_bytes": output.stat().st_size,
        "image_sha256": hash_region(output), "rootfs_bytes": size, "rootfs_sha256": root_hash,
        "template_sha256": hash_region(template), "disk_guid": nt["id"], "app_guid": APP_GUID,
        "app_start_sector": APP_START, "app_sectors": app_sectors, "boot_partition_sha256": boot_hashes,
    })
    if manifest is not None:
        with manifest.open("x") as f:
            json.dump(report, f, sort_keys=True, indent=2)
            f.write("\n")
    print(f"PASS: {output}, preserved all 13 boot partitions, verified rootfs bytes, {output.stat().st_size} bytes")
    print("IMAGE_SHA256=" + report["image_sha256"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("template", help="uncompressed stock B01 SD image")
    parser.add_argument("rootfs", help="NixOS ext4 APP image")
    parser.add_argument("output", help="new regular SD image file")
    parser.add_argument("disk_bytes", type=int, nargs="?", help="exact capacity of target card, in bytes")
    parser.add_argument("--reserve-mib", type=int, default=128, help="minimum space beyond rootfs in APP")
    parser.add_argument("--store-paths", help="expected Nix closureInfo/store-paths")
    parser.add_argument("--registration", help="expected Nix closureInfo/registration")
    parser.add_argument("--system", help="expected built NixOS toplevel")
    parser.add_argument("--manifest", help="new JSON manifest file")
    args = parser.parse_args()
    try:
        assemble(args)
    except (ValueError, OSError, StopIteration) as e:
        parser.exit(1, f"Image validation failed: {e}\n")


if __name__ == "__main__":
    main()
