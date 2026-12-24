#!/usr/bin/env python3
import gzip
import importlib.util
from pathlib import Path
import sys

import msgpack

script = Path(__file__).with_name("prepare_wordlists.py")
spec = importlib.util.spec_from_file_location("prepare_wordlists", script)
if spec is None or spec.loader is None:
    raise RuntimeError("Cannot load prepare_wordlists.py")
module = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = module
spec.loader.exec_module(module)

fixture = [
    {"format": "cB", "version": 1},
    ["и", "the", "a", "hello", "hello", "don't"],
    ["world", "здравствуйте", "привет", "foo bar", "😊", "2026"],
]
payload = gzip.compress(msgpack.packb(fixture, use_bin_type=True))
words = module.words_from_cbpack(payload, max_words=20)
assert words[:4] == ["и", "the", "a", "hello"], words
assert "don't" in words
assert "привет" in words
assert "foo bar" not in words
assert "😊" not in words
assert "2026" not in words
assert len(words) == len(set(words))

index = module.build_prefix_index(
    ["hello", "help", "helium", "hero", "her", "heat", "world", "wonder"],
    max_per_prefix=2,
)
assert index["_top"] == ["hello", "help", "helium"]
assert index["he"] == ["hello", "help"]
assert index["wo"] == ["world", "wonder"]
assert all(len(value) <= 2 for key, value in index.items() if key != "_top")

bad = gzip.compress(msgpack.packb([{"format": "wrong", "version": 1}, []], use_bin_type=True))
try:
    module.words_from_cbpack(bad)
except ValueError:
    pass
else:
    raise AssertionError("Invalid cBpack header was not rejected")

assert module.WORD_FREQ_COMMIT == "912caf64b657478d1dff1138efdc078947d54bb1"
assert module.normalize_word("École") == "école"
print("Compact offline word-index tests passed.")
