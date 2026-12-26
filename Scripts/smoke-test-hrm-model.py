#!/usr/bin/env python3
from pathlib import Path
import sys

import numpy as np
import onnxruntime as ort
import sentencepiece as spm

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("/tmp/deeper-hrm-candidate")
model_path = root / "hrm_grammar_light_ACT4_int8.onnx"
tokenizer_path = root / "t5-spiece.model"
for path in (model_path, tokenizer_path):
    if not path.is_file() or path.stat().st_size == 0:
        raise SystemExit(f"Missing candidate asset: {path}")

options = ort.SessionOptions()
options.intra_op_num_threads = 2
options.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_BASIC
session = ort.InferenceSession(str(model_path), sess_options=options, providers=["CPUExecutionProvider"])
tokenizer = spm.SentencePieceProcessor(model_file=str(tokenizer_path))
inputs = {item.name: item for item in session.get_inputs()}
outputs = [item.name for item in session.get_outputs()]
print("HRM inputs:", [(x.name, x.shape, x.type) for x in session.get_inputs()])
print("HRM outputs:", [(x.name, x.shape, x.type) for x in session.get_outputs()])
if "input_ids" not in inputs or "attention_mask" not in inputs:
    raise SystemExit(f"Unexpected HRM input contract: {list(inputs)}")
if not outputs:
    raise SystemExit("HRM model has no outputs")

def sequence_length(meta):
    shape = meta.shape
    if len(shape) != 2:
        return 256
    value = shape[1]
    return int(value) if isinstance(value, int) and value > 0 else 256

def correct(text: str, language: str) -> str:
    prompt_language = "ruso" if language == "ru" else "ingles"
    prompt = f"corregir {prompt_language}: {text}"
    length = sequence_length(inputs["input_ids"])
    ids = tokenizer.encode(prompt, out_type=int)
    eos = tokenizer.eos_id()
    if eos >= 0:
        ids = ids[: max(0, length - 1)] + [eos]
    else:
        ids = ids[:length]
    mask = [1] * len(ids)
    ids += [tokenizer.pad_id()] * (length - len(ids))
    mask += [0] * (length - len(mask))
    feed = {
        "input_ids": np.asarray([ids], dtype=np.int64),
        "attention_mask": np.asarray([mask], dtype=np.int64),
    }
    # The published reference passes labels=None and language_ids=None.
    # These are optional graph inputs, so deliberately omit them.
    result = session.run(outputs, feed)
    logits = result[0]
    if logits.ndim != 3:
        raise SystemExit(f"Unexpected HRM logits shape: {logits.shape}")
    token_ids = np.argmax(logits, axis=-1)[0].astype(int).tolist()
    cleaned = []
    for token in token_ids:
        if token == tokenizer.eos_id():
            break
        if token != tokenizer.pad_id():
            cleaned.append(token)
    return tokenizer.decode(cleaned).strip()

probes = [
    ("ru", "я будуш делать задание завтра"),
    ("ru", "дети играет во дворе и мне нравиться на них смотреть"),
    ("en", "she go to school every day"),
    ("en", "i has a apple"),
]
for language, sentence in probes:
    result = correct(sentence, language)
    print(f"[{language}] {sentence!r} -> {result!r}", flush=True)
    if not result:
        raise SystemExit(f"HRM returned empty output for {language}")
    if not any(ch.isalpha() for ch in result):
        raise SystemExit(f"HRM returned no readable text for {language}: {result!r}")
print("HRM multilingual ONNX inference smoke test passed.")
