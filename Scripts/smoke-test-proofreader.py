#!/usr/bin/env python3
import sys
import numpy as np
import onnxruntime as ort
import sentencepiece as spm
from pathlib import Path

root = Path("KeyboardExtension/Resources/Proofreader")
encoder_path = root / "gec-encoder-int8.onnx"
decoder_path = root / "gec-decoder-int8.onnx"
tokenizer_path = root / "spm.model"
for path in (encoder_path, decoder_path, tokenizer_path):
    if not path.is_file() or path.stat().st_size == 0:
        raise SystemExit(f"Missing or empty model asset: {path}")

enc = ort.InferenceSession(str(encoder_path), providers=["CPUExecutionProvider"])
dec = ort.InferenceSession(str(decoder_path), providers=["CPUExecutionProvider"])
sp = spm.SentencePieceProcessor(model_file=str(tokenizer_path))
MAX_LEN, PAD, BOS, EOS = 96, 0, 2, 3

if [i.name for i in enc.get_inputs()] != ["src"]:
    raise SystemExit(f"Unexpected encoder inputs: {[i.name for i in enc.get_inputs()]}")
expected = {"tgt", "pos", "memory", "src"}
if not expected.issubset({i.name for i in dec.get_inputs()}):
    raise SystemExit(f"Unexpected decoder inputs: {[i.name for i in dec.get_inputs()]}")

def correct(text: str, lang: str) -> str:
    language_id = sp.piece_to_id(f"<{lang}>")
    if language_id == sp.unk_id():
        raise SystemExit(f"Tokenizer has no dedicated language marker for {lang}")
    ids = [language_id] + sp.encode(text)
    if len(ids) > MAX_LEN:
        raise ValueError(f"Smoke-test sentence too long for model: {lang}")
    src = np.zeros((1, MAX_LEN), dtype=np.int64)
    src[0, :len(ids)] = ids
    memory = enc.run(None, {"src": src})[0]
    tgt = np.zeros((1, MAX_LEN), dtype=np.int64)
    tgt[0, 0] = BOS
    out = []
    for pos in range(min(len(ids) + 8, MAX_LEN - 1)):
        logits = dec.run(None, {
            "tgt": tgt,
            "pos": np.array([pos], dtype=np.int64),
            "memory": memory,
            "src": src,
        })[0]
        nxt = int(np.argmax(logits[0]))
        if nxt == EOS:
            break
        tgt[0, pos + 1] = nxt
        out.append(nxt)
    return sp.decode(out)

probes = {
    "en": "i cant beleive its alredy friday",
    "ru": "я незнаю как правелно написать это предложение",
}
for language, sentence in probes.items():
    output = correct(sentence, language)
    if not output.strip():
        raise SystemExit(f"Model returned empty text for {language}")
    if output.strip().casefold() == sentence.strip().casefold():
        raise SystemExit(f"Model did not change the deliberately corrupted {language} probe: {output!r}")
    print(f"[{language}] {sentence!r} -> {output!r}")
print("ONNX model smoke test passed for Russian and English.")
