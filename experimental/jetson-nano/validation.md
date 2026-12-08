# Hardware validation record — 2026-12-08

These are the results obtained on an original Jetson Nano 4 GB P3450, B01. They are test results, not a claim of NVIDIA official support or exhaustive production qualification.

## Kernel and boot

- All 27 reference patches applied to pinned R35.6.0 kernel. GCC 13.4.0 cross-build produced 1,101 modules; checked the 5.10.216-tegra release, nvgpu vermagic, nvmap dependency, both B01 DTBs, EMC phandle 0x21 and output checksums.
- Built initial ARM64 NixOS 26.05 rootfs with legacy ext4 features; filesystem fsck succeeded, extlinux paths, kernel, initrd, primary DTB and raw XUSB firmware were checked. Verified all 13 stock boot partition bytes and rootfs bytes after writing the authorized microSD.
- Actual hardware boot succeeded with the R32.7.6 boot firmware untouched. Linux 5.10.216-tegra and T210/B01 compatible strings were reported. USB networking and key-authenticated SSH worked. The legacy iptables firewall change was tested, activated with a fallback timer and saved.
- Physical Ethernet, CSI, hardware video, display, and desktop graphics have not been validated on this NixOS port.

## CUDA 11.4

Actual non-root GPU checks showed NVIDIA Tegra X1, compute capability 5.3, CUDA driver/runtime version 11040. Driver and runtime context creation, PTX JIT, memory transfer and vector-add ran at counts 1, 255, 256, 257, 50,000 and 1,048,579. Every compared result matched, including 64 launches of the largest case. NVRTC compiled compute_53 PTX; native nvcc compiled CUDA/C++ targeting sm_53. Both passed. The nvcc wrapper was fixed to use canonical argv0, preserving its relative paths through the NixOS system-profile symlink. Normal-profile compilation with LD_LIBRARY_PATH removed and execution passed after reboot into generation 4.

## cuBLAS, cuDNN and TensorRT

The three inference package derivations built with **zero unresolved ELF dependencies**. The fourteen NVIDIA input archives matched their pinned SHA-256 hashes. The development program compiled natively and successfully instantiated the cuBLAS/cuDNN contexts and TensorRT runtime, builder and ONNX parser. It confirmed DLA cores = 0.

Results of the installed checks after reboot into the final generation 5:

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

Final boot status: NixOS generation 5, `systemctl is-system-running` = `running`, zero failed units, SSH/firewall/DHCP/USB gadget active, 4.6 GiB used and 51 GiB free on the 58 GiB APP partition. GPU temperature after the short tests was approximately 33.5 C.

The validated system was installed through an initial SD card build and successive NixOS generation updates; a newly built all-in-one inference SD image has not been boot-tested. No QSPI, eFuses, or other boot firmware settings were modified. Previous generations remained available for rollback.
