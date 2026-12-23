#!/usr/bin/env python3
"""Download and prepare small offline RU/EN frequency wordlists for Deeper.

The source data is rspeer/wordfreq and is distributed under CC BY-SA 4.0.
The project is pinned to an immutable Git commit; no user text is uploaded.
"""
from __future__ import annotations

import argparse
import gzip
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
        path = output_dir / f"{language}_frequency.txt"
        path.write_text("\n".join(words) + "\n", encoding="utf-8")
        counts[language] = len(words)
        print(f"Prepared {language}: {len(words):,} words -> {path} ({path.stat().st_size:,} bytes)")
    return counts


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--output-dir",
        type=Path,
        default=Path("KeyboardExtension/Resources/Dictionary"),
    )
    parser.add_argument("--max-words", type=int, default=DEFAULT_MAX_WORDS)
    args = parser.parse_args()
    max_words = max(10_000, min(args.max_words, 100_000))
    try:
        counts = prepare(args.output_dir, max_words=max_words)
    except Exception as exc:  # noqa: BLE001 - CI must fail with an explicit reason
        print(f"ERROR: dictionary preparation failed: {exc}", file=sys.stderr)
        return 1
    if set(counts) != {"en", "ru"}:
        print(f"ERROR: expected both RU and EN lists, got {counts}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
