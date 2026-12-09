# SPDX-License-Identifier: MIT
"""Generate a tiny ONNX Add graph from standard protobuf wire fields."""
from pathlib import Path
import sys

def varint(n):
    data = bytearray()
    while n >= 128:
        data.append((n & 127) | 128)
        n >>= 7
    data.append(n)
    return bytes(data)

def integer(field, value):
    return varint(field << 3) + varint(value)

def message(field, value):
    if isinstance(value, str):
        value = value.encode("utf-8")
    return varint((field << 3) | 2) + varint(len(value)) + value

def tensor_value(name):
    # ValueInfoProto(type=TensorProto.FLOAT, shape=[4]).
    shape = message(1, integer(1, 4))
    tensor_type = integer(1, 1) + message(2, shape)
    return message(1, name) + message(2, message(1, tensor_type))

node = message(1, "x") + message(1, "y") + message(2, "z") + message(3, "addition") + message(4, "Add")
graph = message(1, node) + message(2, "arithmetic") + message(11, tensor_value("x")) + message(11, tensor_value("y")) + message(12, tensor_value("z"))
model = integer(1, 8) + message(2, "nano-arithmetic-check") + message(7, graph) + message(8, integer(2, 13))
Path(sys.argv[1]).write_bytes(model)
