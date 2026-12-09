# SPDX-License-Identifier: MIT
"""Exercise the regular Nixpkgs PyCUDA package on the real Tegra X1."""
import numpy as np
import pycuda.driver as drv
from pycuda.compiler import SourceModule

drv.init()
gpu = drv.Device(0)
assert gpu.compute_capability() == (5, 3), gpu.compute_capability()
assert drv.get_version()[:2] == (11, 4), drv.get_version()
assert drv.get_driver_version() == 11040, drv.get_driver_version()
print(f"PYCUDA_GPU={gpu.name()} SM={gpu.compute_capability()}", flush=True)
context = gpu.make_context()
try:
    module = SourceModule(
        "__global__ void twice(float *data) { data[threadIdx.x] *= 2; }",
        arch="compute_53",
        code="sm_53",
        cache_dir=False,
    )
    data = np.arange(32, dtype=np.float32)
    expected = data * 2
    module.get_function("twice")(drv.InOut(data), block=(32, 1, 1), grid=(1, 1))
    assert np.array_equal(data, expected), data
    print("PYCUDA_SOURCE_MODULE=PASS", flush=True)
finally:
    context.pop()
