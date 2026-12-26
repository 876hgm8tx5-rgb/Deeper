#!/usr/bin/env python3
import json
from pathlib import Path
import sys

import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("/tmp/deeper-sage-ru")
required = ["encoder_model.int8.onnx", "decoder_model.int8.onnx", "tokenizer.json", "config.json"]
for name in required:
    path = root / name
    if not path.is_file() or path.stat().st_size == 0:
        raise SystemExit(f"Missing SAGE asset: {path}")

config = json.loads((root / "config.json").read_text())
start_id = config.get("decoder_start_token_id")
eos_id = config.get("eos_token_id")
if start_id is None or eos_id is None:
    raise SystemExit("SAGE config does not define decoder_start_token_id and eos_token_id")

tokenizer = Tokenizer.from_file(str(root / "tokenizer.json"))
options = ort.SessionOptions()
options.intra_op_num_threads = 2
options.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_BASIC
encoder = ort.InferenceSession(str(root / "encoder_model.int8.onnx"), sess_options=options, providers=["CPUExecutionProvider"])
decoder_path = Path(sys.argv[2]) if len(sys.argv) > 2 else root / "decoder_model.int8.onnx"
decoder = ort.InferenceSession(str(decoder_path), sess_options=options, providers=["CPUExecutionProvider"])
print("SAGE encoder inputs:", [(x.name, x.shape, x.type) for x in encoder.get_inputs()])
print("SAGE decoder inputs:", [(x.name, x.shape, x.type) for x in decoder.get_inputs()])
print("SAGE decoder outputs:", [(x.name, x.shape, x.type) for x in decoder.get_outputs()])

def correct(text: str, max_new_tokens: int = 128) -> str:
    ids = np.asarray([tokenizer.encode(text).ids], dtype=np.int64)
    mask = np.ones_like(ids, dtype=np.int64)
    hidden = encoder.run(None, {"input_ids": ids, "attention_mask": mask})[0]
    decoder_ids = [int(start_id)]
    for _ in range(max_new_tokens):
        logits = decoder.run(None, {
            "decoder_input_ids": np.asarray([decoder_ids], dtype=np.int64),
            "encoder_hidden_states": hidden,
            "encoder_attention_mask": mask,
        })[0]
        next_id = int(np.argmax(logits[0, -1]))
        if next_id == int(eos_id):
            break
        decoder_ids.append(next_id)
    return tokenizer.decode(decoder_ids[1:], skip_special_tokens=True).strip()

probes = [
    ("привет подскажи пожалуста во сколько мы сигодня сазвонимся",
     ["пожалуйста", "сегодня", "созвонимся"]),
    ("я незнаю как правелно написать это предложение",
     ["не знаю", "правильно"]),
    ("Я уже подготовил документы, но пока не отправил их.",
     []),
]
for sentence, expected in probes:
    output = correct(sentence)
    print(f"[ru] {sentence!r} -> {output!r}", flush=True)
    if not output or not any(ch.isalpha() for ch in output):
        raise SystemExit("SAGE returned empty or unreadable output")
    if expected:
        matches = sum(token in output.casefold() for token in expected)
        if matches < min(2, len(expected)):
            raise SystemExit(f"SAGE did not correct enough expected errors ({matches}/{len(expected)}): {output!r}")
print("SAGE Russian ONNX inference smoke test passed.")
