#!/usr/bin/env python3
import gzip
import importlib.util
from pathlib import Path
import sys

import msgpack

script = Path(__file__).with_name("prepare_russian_dictionary.py")
spec = importlib.util.spec_from_file_location("prepare_russian_dictionary", script)
if spec is None or spec.loader is None:
    raise RuntimeError("Cannot load Russian dictionary builder")
module = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = module
spec.loader.exec_module(module)

fixture = [
    {"format": "cB", "version": 1},
    ["привет", "Здравствуйте", "ёж", "hello", "дом", "привет", "123", "дом 2", "😊"],
    ["спасибо", "пожалуйста", "пока"],
]
payload = gzip.compress(msgpack.packb(fixture, use_bin_type=True))
decoded = module.decode_cBpack(payload, max_words=20)
words = [word for word, _ in decoded]
assert words == ["привет", "здравствуйте", "ёж", "дом", "спасибо", "пожалуйста", "пока"], words
assert all(frequency > 0 for _, frequency in decoded)
assert len(words) == len(set(words))
assert decoded[0][1] > decoded[-1][1]
assert module.WORD_FREQ_COMMIT == "912caf64b657478d1dff1138efdc078947d54bb1"
try:
    module.decode_cBpack(gzip.compress(msgpack.packb([{"format": "wrong", "version": 1}], use_bin_type=True)))
except ValueError:
    pass
else:
    raise AssertionError("Invalid cBpack header was not rejected")
print("Russian dictionary preparation tests passed.")
