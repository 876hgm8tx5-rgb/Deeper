#!/usr/bin/env bash
set -euo pipefail

DEST="${1:-${RUNNER_TEMP:-/tmp}/deeper-hrm-candidate}"
mkdir -p "$DEST"

python - "$DEST" <<'PY'
import hashlib
import shutil
import sys
from pathlib import Path
from huggingface_hub import hf_hub_download

destination = Path(sys.argv[1])
assets = [
    (
        "dreuxx26/HRM-Grammar-Light_ONNX-int8",
        "145415cd316f42dd0a95abbd36a31562205e0eb3",
        "hrm_grammar_light_ACT4_int8.onnx",
        "hrm_grammar_light_ACT4_int8.onnx",
        80_000_000,
    ),
    (
        "google-t5/t5-small",
        "df1b051c49625cf57a3d0d8d3863ed4d13564fe4",
        "spiece.model",
        "t5-spiece.model",
        700_000,
    ),
]
for repo, revision, filename, output_name, minimum in assets:
    target = destination / output_name
    if target.is_file() and target.stat().st_size >= minimum:
        print(f"Cached candidate asset: {output_name} ({target.stat().st_size:,} bytes)")
        continue
    source = Path(hf_hub_download(repo_id=repo, filename=filename, revision=revision))
    size = source.stat().st_size
    if size < minimum:
        raise SystemExit(f"Refusing undersized {output_name}: {size:,} bytes")
    temporary = target.with_suffix(target.suffix + ".partial")
    shutil.copyfile(source, temporary)
    if temporary.stat().st_size != size:
        raise SystemExit(f"Copy verification failed for {output_name}")
    temporary.replace(target)
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    print(f"READY {output_name}: {size:,} bytes SHA256={digest}", flush=True)
print("Pinned HRM model candidate and T5 tokenizer are ready.")
PY

test -s "$DEST/hrm_grammar_light_ACT4_int8.onnx"
test -s "$DEST/t5-spiece.model"
