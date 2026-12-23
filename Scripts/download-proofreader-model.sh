#!/usr/bin/env bash
set -euo pipefail

REVISION="2d98b65b6420b9ab8ddf1ae240ac6857f928bdb7"
BASE="https://huggingface.co/Loke-60000/gl-keyboard-correction/resolve/${REVISION}"
DEST="KeyboardExtension/Resources/Proofreader"
mkdir -p "$DEST"

for file in gec-encoder-int8.onnx gec-decoder-int8.onnx spm.model; do
  echo "Downloading pinned offline proofreader asset: $file"
  curl --fail --location --retry 4 --retry-delay 2 --retry-all-errors \
    "$BASE/$file" -o "$DEST/$file"
  test -s "$DEST/$file"
  shasum -a 256 "$DEST/$file"
done

echo "Offline proofreader assets are ready for bundling."
