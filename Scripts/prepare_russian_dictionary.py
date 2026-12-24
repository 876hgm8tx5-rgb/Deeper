#!/usr/bin/env python3
"""Build a frequency-ranked Russian dictionary from pinned wordfreq data.

The source is immutable and licensed CC BY-SA 4.0. The output is bundled in
the keyboard extension and read offline; no typed text is ever uploaded.
"""
from __future__ import annotations

import gzip
import re
import unicodedata
import urllib.request
from pathlib import Path

import msgpack

WORD_FREQ_COMMIT = "912caf64b657478d1dff1138efdc078947d54bb1"
SOURCE_URL = (
    "https://raw.githubusercontent.com/rspeer/wordfreq/"
    f"{WORD_FREQ_COMMIT}/wordfreq/data/small_ru.msgpack.gz"
)
DEFAULT_OUTPUT = Path("Core/Resources/russian-frequency.txt")
MAX_WORDS = 60_000
WORD_RE = re.compile(r"^[^\W\d_]+$", re.UNICODE)


def normalize_word(value: str) -> str | None:
    word = unicodedata.normalize("NFC", value).casefold().strip()
    if not word or len(word) > 48 or not WORD_RE.fullmatch(word):
        return None
    if not any("\u0400" <= char <= "\u04FF" for char in word):
        return None
    return word


def decode_cBpack(payload: bytes, max_words: int = MAX_WORDS) -> list[tuple[str, int]]:
    try:
        data = msgpack.unpackb(gzip.decompress(payload), raw=False, strict_map_key=False)
    except Exception as exc:
        raise ValueError(f"Cannot decode wordfreq cBpack: {exc}") from exc

    if not isinstance(data, list) or not data:
        raise ValueError("wordfreq cBpack payload must be a non-empty array")
    header = data[0]
    if not isinstance(header, dict) or header.get("format") != "cB" or header.get("version") != 1:
        raise ValueError(f"Unexpected wordfreq cBpack header: {header!r}")

    output: list[tuple[str, int]] = []
    seen: set[str] = set()
    for band in data[1:]:
        if not isinstance(band, list):
            raise ValueError("wordfreq frequency band must be an array")
        for raw in band:
            if not isinstance(raw, str):
                continue
            word = normalize_word(raw)
            if word is None or word in seen:
                continue
            seen.add(word)
            rank = len(output)
            # FrequencyLexicon uses relative positive weights to rank matches.
            output.append((word, max(1, 1_000_000_000 - rank)))
            if len(output) >= max_words:
                return output
    return output


def prepare(output: Path = DEFAULT_OUTPUT, max_words: int = MAX_WORDS) -> int:
    request = urllib.request.Request(
        SOURCE_URL,
        headers={"User-Agent": "Deeper-iOS-keyboard-build/1.0", "Accept": "application/octet-stream"},
    )
    with urllib.request.urlopen(request, timeout=120) as response:
        payload = response.read()
    if not payload:
        raise RuntimeError("Downloaded Russian word-frequency data is empty")

    entries = decode_cBpack(payload, max_words=max_words)
    if len(entries) < 20_000:
        raise RuntimeError(f"Only {len(entries)} Russian words decoded; refusing a partial dictionary")

    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(
        "".join(f"{word} {frequency}\n" for word, frequency in entries),
        encoding="utf-8",
    )
    print(f"Prepared {len(entries):,} Russian words -> {output} ({output.stat().st_size:,} bytes)")
    return len(entries)


if __name__ == "__main__":
    prepare()
