#!/usr/bin/env bash
set -euo pipefail

DEST="${1:-${RUNNER_TEMP:-/tmp}/deeper-sage-ru}"
mkdir -p "$DEST"

python - "$DEST" <<'PY'
import hashlib
import shutil
import sys
from pathlib import Path
from huggingface_hub import hf_hub_download

repo = "davnozdubv/sage-ru-dictation-onnx"
revision = "918d6950a22b3678e646ae13c79b10b528587535"
destination = Path(sys.argv[1])
assets = [
    ("encoder_model.int8.onnx", "encoder_model.int8.onnx", 40_000_000),
    ("decoder_model.int8.onnx", "decoder_model.int8.onnx", 140_000_000),
    ("tokenizer.json", "tokenizer.json", 4_000_000),
    ("tokenizer_config.json", "tokenizer_config.json", 100),
    ("config.json", "config.json", 100),
    ("generation_config.json", "generation_config.json", 100),
]
for filename, output_name, minimum in assets:
    target = destination / output_name
    if target.is_file():
        existing_size = target.stat().st_size
        # The final bundled decoder is intentionally quantized to ~78 MB.
        # Preserve that validated output instead of replacing it with the
        # 140+ MB upstream source on every CI run.
        is_final_quantized_decoder = (
            output_name == "decoder_model.int8.onnx"
            and 60_000_000 <= existing_size < 140_000_000
        )
        if existing_size >= minimum or is_final_quantized_decoder:
            print(f"Cached SAGE asset: {output_name} ({existing_size:,} bytes)")
            continue
    source = Path(hf_hub_download(repo_id=repo, filename=filename, revision=revision))
    size = source.stat().st_size
    if size < minimum:
        raise SystemExit(f"Refusing undersized SAGE asset {output_name}: {size:,} bytes")
    temporary = target.with_suffix(target.suffix + ".partial")
    shutil.copyfile(source, temporary)
    if temporary.stat().st_size != size:
        raise SystemExit(f"Copy verification failed for {output_name}")
    temporary.replace(target)
    digest = hashlib.sha256(target.read_bytes()).hexdigest()
    print(f"READY {output_name}: {size:,} bytes SHA256={digest}", flush=True)
print("Pinned SAGE Russian correction model is ready.")
PY

for asset in encoder_model.int8.onnx decoder_model.int8.onnx tokenizer.json tokenizer_config.json config.json; do
  test -s "$DEST/$asset"
done
