# SPDX-License-Identifier: MIT
import json
import pathlib
import sys

events = json.loads(pathlib.Path(sys.argv[1]).read_text())
providers = {
    e["args"]["provider"]
    for e in events
    if e.get("cat") == "Node"
    and e.get("args", {}).get("op_name") == "Add"
    and "provider" in e.get("args", {})
}
assert providers == {"CUDAExecutionProvider"}, providers
print("ONNX_CUDA_PROVIDER=PASS")
