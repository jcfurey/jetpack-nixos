#!/usr/bin/env python3
"""Verify the Nano ARM64 modules against the public cert in the kernel Image.

This verifies detached PKCS#7 content signatures against the kernel's own
embedded trust anchor, not an external CA trust chain. It never reads a private
signing key or loads a module. Run on the completed checksummed kernel bundle.
"""

from pathlib import Path
import struct
import subprocess
import sys
import tempfile


def verify(root: Path) -> None:
    subprocess.run(
        ["sha256sum", "--quiet", "-c", "SHA256SUMS"], cwd=root, check=True
    )
    image = (root / "Image").read_bytes()
    assert image[56:60] == b"ARMd", "Expected a raw ARM64 kernel Image"
    names = {"_text", "system_certificate_list", "system_certificate_list_size"}
    syms = {}
    for line in (root / "System.map").read_text().splitlines():
        fields = line.split()
        if len(fields) == 3 and fields[2] in names:
            syms[fields[2]] = int(fields[0], 16)
    start = syms["system_certificate_list"] - syms["_text"]
    size_offset = syms["system_certificate_list_size"] - syms["_text"]
    size = struct.unpack_from("<Q", image, size_offset)[0]
    assert 0 < size <= size_offset - start <= 16384, "Unexpected certificate list"
    cert = image[start : start + size]
    modules = sorted((root / "lib/modules/5.10.216-tegra").rglob("*.ko"))
    assert len(modules) == 1101, "Unexpected module count for the pinned config"
    marker = b"~Module signature appended~\n"
    with tempfile.TemporaryDirectory(prefix="nano-kernel-signature-") as work:
        tmp = Path(work)
        (tmp / "cert.der").write_bytes(cert)
        subprocess.run(
            [
                "openssl", "x509", "-inform", "DER", "-in", str(tmp / "cert.der"),
                "-out", str(tmp / "cert.pem"),
            ],
            check=True,
        )
        for i, module in enumerate(modules, 1):
            data = module.read_bytes()
            assert data[:4] == b"\x7fELF" and data[4:6] == b"\x02\x01", module
            assert struct.unpack_from("<H", data, 18)[0] == 183, module
            assert data.endswith(marker), module
            trailer = data[-len(marker) - 12 : -len(marker)]
            siglen = struct.unpack_from(">I", trailer, 8)[0]
            assert trailer[2] == 2 and 0 < siglen < len(data) - len(marker) - 12, module
            end = len(data) - len(marker) - 12 - siglen
            (tmp / "module.bin").write_bytes(data[:end])
            (tmp / "module.sig").write_bytes(data[end : end + siglen])
            result = subprocess.run(
                [
                    "openssl", "cms", "-verify", "-binary", "-inform", "DER",
                    "-in", str(tmp / "module.sig"), "-content", str(tmp / "module.bin"),
                    "-certfile", str(tmp / "cert.pem"), "-noverify", "-out", "/dev/null",
                ],
                capture_output=True,
            )
            assert result.returncode == 0, (module, result.stderr.decode(errors="replace"))
            if i % 250 == 0:
                print(f"SIGNATURES_VERIFIED={i}", flush=True)
    assert not any(p.suffix in (".pem", ".key") for p in root.rglob("*"))
    print(f"ALL_{len(modules)}_AARCH64_MODULE_SIGNATURES_MATCH_EMBEDDED_KERNEL_CERT=PASS")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(f"Usage: {sys.argv[0]} KERNEL_BUNDLE")
    verify(Path(sys.argv[1]).resolve())
