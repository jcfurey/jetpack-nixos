# SPDX-License-Identifier: MIT
"""Check the packaged cv2 module with synthetic numeric matrices on Tegra X1."""
import cv2
import numpy as np

assert cv2.__version__.startswith("4.13."), cv2.__version__
assert cv2.cuda.getCudaEnabledDeviceCount() > 0
cv2.cuda.setDevice(0)
x = np.array([[1, 2], [3, 4]], dtype=np.float32)
y = np.array([[5, 6], [7, 8]], dtype=np.float32)
a, b = cv2.cuda_GpuMat(), cv2.cuda_GpuMat()
a.upload(x)
b.upload(y)
np.testing.assert_array_equal(cv2.cuda.add(a, b).download(), x + y)
print("CV2_CUDA_ADD=PASS")
result = cv2.cuda.gemm(a, b, 1.0, cv2.cuda_GpuMat(), 0.0)
np.testing.assert_allclose(result.download(), x @ y, rtol=0, atol=1e-5)
print("CV2_CUDA_GEMM=PASS")
print(f"OPENCV={cv2.__version__} NUMPY={np.__version__}")
