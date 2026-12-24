#!/usr/bin/env python3
"""Download pinned RU/EN frequency data and build compact offline prefix indexes.

Upstream word-frequency data is CC BY-SA 4.0. The output preserves frequency
order and retains a bounded number of candidates per two-character prefix.
"""
from __future__ import annotations

import argparse
import gzip
import json
import re
import sys
import unicodedata
import urllib.request
from pathlib import Path

import msgpack

WORD_FREQ_COMMIT = "912caf64b657478d1dff1138efdc078947d54bb1"
WORD_FREQ_BASE = (
    "https://raw.githubusercontent.com/rspeer/wordfreq/"
    + WORD_FREQ_COMMIT
    + "/wordfreq/data/small_{language}.msgpack.gz"
)
DEFAULT_MAX_WORDS = 60_000
DEFAULT_MAX_PER_PREFIX = 16
WORD_RE = re.compile(r"^[^\W\d_]+(?:['’\-][^\W\d_]+)*$", re.UNICODE)


def normalize_word(value: str) -> str | None:
    word = unicodedata.normalize("NFC", value).casefold().strip()
    if not word or len(word) > 36 or not WORD_RE.fullmatch(word):
        return None
    return word


def words_from_cbpack(payload: bytes, max_words: int = DEFAULT_MAX_WORDS) -> list[str]:
    """Decode wordfreq's gzipped cBpack format into descending-frequency words."""
    try:
        data = msgpack.unpackb(gzip.decompress(payload), raw=False, strict_map_key=False)
    except Exception as exc:  # noqa: BLE001 - include a clear data-source error
        raise ValueError(f"Invalid wordfreq cBpack payload: {exc}") from exc

    if not isinstance(data, list) or not data:
        raise ValueError("Wordfreq cBpack must decode to a non-empty list")
    header = data[0]
    if not isinstance(header, dict) or header.get("format") != "cB" or header.get("version") != 1:
        raise ValueError(f"Unexpected wordfreq cBpack header: {header!r}")

    output: list[str] = []
    seen: set[str] = set()
    for bucket in data[1:]:
        if not isinstance(bucket, list):
            raise ValueError("Wordfreq cBpack frequency bucket is not a list")
        for raw_word in bucket:
            if not isinstance(raw_word, str):
                continue
            word = normalize_word(raw_word)
            if word is None or word in seen:
                continue
            seen.add(word)
            output.append(word)
            if len(output) >= max_words:
                return output
    return output


def build_prefix_index(
    words: list[str],
    max_per_prefix: int = DEFAULT_MAX_PER_PREFIX,
) -> dict[str, list[str]]:
    """Keep only the most frequent candidates for each two-character prefix."""
    if max_per_prefix < 1:
        raise ValueError("max_per_prefix must be positive")
    index: dict[str, list[str]] = {"_top": words[:3]}
    for word in words:
        if len(word) < 2:
            continue
        key = word[:2]
        bucket = index.setdefault(key, [])
        if len(bucket) < max_per_prefix:
            bucket.append(word)
    return index


def download(url: str) -> bytes:
    request = urllib.request.Request(
        url,
        headers={"User-Agent": "DeeperKeyboard-build/1.0", "Accept": "application/octet-stream"},
    )
    with urllib.request.urlopen(request, timeout=90) as response:
        if response.status != 200:
            raise RuntimeError(f"Download failed: HTTP {response.status} for {url}")
        payload = response.read()
    if not payload:
        raise RuntimeError(f"Downloaded an empty file from {url}")
    return payload


def prepare(
    output_dir: Path,
    languages: tuple[str, ...] = ("en", "ru"),
    max_words: int = DEFAULT_MAX_WORDS,
    max_per_prefix: int = DEFAULT_MAX_PER_PREFIX,
) -> dict[str, int]:
    output_dir.mkdir(parents=True, exist_ok=True)
    counts: dict[str, int] = {}
    for language in languages:
        if language not in {"en", "ru"}:
            raise ValueError(f"Unsupported language: {language}")
        url = WORD_FREQ_BASE.format(language=language)
        payload = download(url)
        words = words_from_cbpack(payload, max_words=max_words)
        if len(words) < 10_000:
            raise RuntimeError(f"Only {len(words)} {language} words decoded; refusing partial list")

        index = build_prefix_index(words, max_per_prefix=max_per_prefix)
        path = output_dir / f"{language}_prefix_index.json"
        path.write_text(
            json.dumps(index, ensure_ascii=False, separators=(",", ":")) + "\n",
            encoding="utf-8",
        )
        indexed_words = sum(len(bucket) for key, bucket in index.items() if key != "_top")
        counts[language] = len(words)
        print(
            f"Prepared {language}: {len(words):,} source words, "
            f"{indexed_words:,} indexed candidates -> {path} ({path.stat().st_size:,} bytes)"
        )
    return counts


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=Path("KeyboardExtension/Resources/Dictionary"),
    )
    parser.add_argument("--max-words", type=int, default=DEFAULT_MAX_WORDS)
    parser.add_argument("--max-per-prefix", type=int, default=DEFAULT_MAX_PER_PREFIX)
    args = parser.parse_args()
    max_words = max(10_000, min(args.max_words, 100_000))
    max_per_prefix = max(1, min(args.max_per_prefix, 64))
    try:
        counts = prepare(args.output_dir, max_words=max_words, max_per_prefix=max_per_prefix)
    except Exception as exc:  # noqa: BLE001 - CI must fail with an explicit reason
        print(f"ERROR: word-index preparation failed: {exc}", file=sys.stderr)
        return 1
    if set(counts) != {"en", "ru"}:
        print(f"ERROR: expected both RU and EN indexes, got {counts}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
