#!/usr/bin/env python3
from pathlib import Path
import sys

import onnx
from onnxruntime.quantization import QuantType, quantize_dynamic

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("/tmp/deeper-sage-ru")
source = root / "decoder_model.int8.onnx"
destination = root / "decoder_model.lmhead-int8.onnx"
if not source.is_file():
    raise SystemExit(f"Missing SAGE decoder: {source}")

model = onnx.load(str(source), load_external_data=False)
candidates = [
    node for node in model.graph.node
    if node.op_type == "MatMul"
    and ("lm_head" in node.name.lower() or any("lm_head" in item.lower() for item in node.input))
]
print("SAGE output-projection nodes:", [(n.name, n.op_type, list(n.input)) for n in candidates])
if len(candidates) != 1:
    raise SystemExit(f"Expected one lm_head MatMul node, found {len(candidates)}")
target = candidates[0].name

quantize_dynamic(
    model_input=str(source),
    model_output=str(destination),
    weight_type=QuantType.QUInt8,
    per_channel=True,
    op_types_to_quantize=["MatMul"],
    nodes_to_quantize=[target],
)
if not destination.is_file() or destination.stat().st_size == 0:
    raise SystemExit("Quantized SAGE decoder was not created")
onnx.checker.check_model(str(destination))
print(
    f"READY quantized decoder: {destination.stat().st_size:,} bytes "
    f"(original {source.stat().st_size:,}; saved "
    f"{source.stat().st_size - destination.stat().st_size:,} bytes)"
)
