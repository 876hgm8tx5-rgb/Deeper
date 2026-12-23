#!/usr/bin/env bash
set -euo pipefail

# Pin the model revision so CI always bundles the same offline assets.
REPO_ID="Loke-60000/gl-keyboard-correction"
REVISION="2d98b65b6420b9ab8ddf1ae240ac6857f928bdb7"
DEST="KeyboardExtension/Resources/Proofreader"
mkdir -p "$DEST"

# huggingface_hub uses hf_xet for Xet-backed model files. Unlike the old curl
# redirect path, it downloads through the Hub's cache-aware Xet client and can
# reuse already downloaded chunks across workflow runs via HF_HOME.
python - <<'PY'
import hashlib
import os
import shutil
import sys
import time
from pathlib import Path

from huggingface_hub import hf_hub_download

repo_id = "Loke-60000/gl-keyboard-correction"
revision = "2d98b65b6420b9ab8ddf1ae240ac6857f928bdb7"
destination = Path("KeyboardExtension/Resources/Proofreader")
destination.mkdir(parents=True, exist_ok=True)

assets = {
    "gec-encoder-int8.onnx": 1_000_000,
    "gec-decoder-int8.onnx": 1_000_000,
    "spm.model": 10_000,
}

for filename, minimum_size in assets.items():
    target = destination / filename
    if target.is_file() and target.stat().st_size >= minimum_size:
        print(f"Already present: {filename} ({target.stat().st_size:,} bytes)")
        continue

    for attempt in range(1, 6):
        try:
            print(f"Fetching {filename} from {repo_id}@{revision} (attempt {attempt}/5)", flush=True)
            cached_file = Path(
                hf_hub_download(
                    repo_id=repo_id,
                    filename=filename,
                    revision=revision,
                )
            )
            size = cached_file.stat().st_size
            if size < minimum_size:
                raise RuntimeError(
                    f"{filename} is unexpectedly small ({size} bytes); refusing to bundle an incomplete response"
                )

            temporary = target.with_name(target.name + ".partial")
            shutil.copyfile(cached_file, temporary)
            if temporary.stat().st_size != size:
                raise RuntimeError(f"Copy verification failed for {filename}")
            temporary.replace(target)

            digest = hashlib.sha256()
            with target.open("rb") as stream:
                for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                    digest.update(chunk)
            print(f"READY {filename}: {size:,} bytes SHA256={digest.hexdigest()}", flush=True)
            break
        except Exception as error:
            if attempt == 5:
                raise
            delay = (5, 15, 30, 60)[attempt - 1]
            print(
                f"Download failed for {filename}: {type(error).__name__}: {error}. "
                f"Retrying in {delay}s; cached Xet chunks will be reused.",
                file=sys.stderr,
                flush=True,
            )
            time.sleep(delay)

print("All pinned offline proofreader assets are ready.", flush=True)
PY

for file in gec-encoder-int8.onnx gec-decoder-int8.onnx spm.model; do
  test -s "$DEST/$file"
done
