# Offline RU/EN correction model for NOVA

## Selected model

Repository: https://huggingface.co/Loke-60000/gl-keyboard-correction  
Pinned revision: `2d98b65b6420b9ab8ddf1ae240ac6857f928bdb7`  
License: Apache-2.0  
Model size: 13.5M parameters; int8 ONNX encoder/decoder about 27 MB total.

The model card describes spelling and sentence correction for mobile keyboards, with language markers for `en`, `fr`, `de`, `es`, `it`, `pt_br`, `ru`, `ar`, `ko`, and `ja` (the author explicitly warns not to use it for Japanese). NOVA uses the supported `ru` and `en` markers only.

## Files

- `gec-encoder-int8.onnx`
- `gec-decoder-int8.onnx`
- `spm.model`

CI downloads the files from the pinned immutable Hugging Face revision, runs the model on deliberately corrupted Russian and English probes using Python ONNX Runtime + SentencePiece, then includes the files in the keyboard extension bundle. There is no runtime download and no network request with user text.

## Inference contract

The model card specifies fixed sequence length 96, padding ID 0, beginning-of-sequence ID 2, end-of-sequence ID 3. Source IDs consist of the language marker followed by SentencePiece IDs. The encoder receives `src`; the decoder receives `tgt`, `pos`, `memory`, and `src`. NOVA uses greedy decoding and the same maximum-step rule from the model card (`min(sourceLength + 8, 95)`). Long input is chunked at word boundaries.

## Performance and limitations

The model card reports about 25 ms per sentence on two CPU threads, based on Android/JVM measurements, and estimates phones may be 3–5x slower. Do not treat that number as an iPhone benchmark. The extension loads the sessions lazily only after the manual wand action, uses one intra-op thread, disables ORT's CPU memory arena and memory-pattern cache, and unloads the model when proofreading is complete or iOS sends a memory warning.

Apple documents that custom keyboards run in a separate process with a device-dependent memory limit and are terminated if they exceed it. This is why the model is small and not loaded during ordinary typing. The target iPhone still needs an on-device test for peak memory and inference duration.

The model is not YandexGPT and will not reproduce its generative quality exactly. It is an offline spelling/sentence-correction model. NOVA shows suggested changes for review and never silently replaces text.
