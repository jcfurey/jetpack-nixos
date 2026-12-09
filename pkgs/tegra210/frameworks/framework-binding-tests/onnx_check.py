# SPDX-License-Identifier: MIT
"""Test the upstream Python API and actual CUDA provider using a local Add graph."""
import json
import pathlib
import sys
import tempfile

import numpy as np
import onnxruntime as ort

assert ort.__version__ == "1.12.1", ort.__version__
assert "CUDAExecutionProvider" in ort.get_available_providers()
with tempfile.TemporaryDirectory() as d:
    options = ort.SessionOptions()
    options.intra_op_num_threads = 1
    options.graph_optimization_level = ort.GraphOptimizationLevel.ORT_DISABLE_ALL
    options.enable_profiling = True
    options.profile_file_prefix = str(pathlib.Path(d) / "numeric")
    session = ort.InferenceSession(
        sys.argv[1], sess_options=options,
        providers=[("CUDAExecutionProvider", {"device_id": 0, "gpu_mem_limit": 128 * 1024**2}),
                   "CPUExecutionProvider"],
    )
    session.disable_fallback()
    assert "CUDAExecutionProvider" in session.get_providers()
    x = np.array([1, 2, 3, 4], dtype=np.float32)
    y = np.array([5, 6, 7, 8], dtype=np.float32)
    (z,) = session.run(["z"], {"x": x, "y": y})
    np.testing.assert_array_equal(z, x + y)
    print("ORT_PYTHON_ADD=PASS")
    profile = json.loads(pathlib.Path(session.end_profiling()).read_text())
    providers = {
        e["args"]["provider"] for e in profile
        if e.get("cat") == "Node" and e.get("args", {}).get("op_name") == "Add"
        and "provider" in e.get("args", {})
    }
    assert providers == {"CUDAExecutionProvider"}, providers
    print("ORT_PYTHON_CUDA_PROVIDER=PASS")
print(f"ONNXRUNTIME={ort.__version__} NUMPY={np.__version__}")
