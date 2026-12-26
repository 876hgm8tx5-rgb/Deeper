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


## Higher-quality language-specific candidates (research, 2026-12-26)

The supplied Yandex IPA was inspected separately; see `Yandex-IPA-AUDIT.md`. Its RU/EN suggestion bundles are proprietary binary bundles, not plain Hunspell dictionaries, so they cannot be dropped into the current JSON prefix-index reader.

### Russian: Proofbird GECToR

Repository: https://huggingface.co/proofbird/gector-bert-ru  
Pinned candidate revision: `v1.1.1` (the model card identifies this as the 2026-12-24 release)  
Model-file license: Apache-2.0, with its NOTICE retained.  
Important separate asset: `verb-form-vocab.txt` is derived from OpenCorpora and licensed CC BY-SA 3.0; it must retain attribution and share-alike terms if bundled.

This is a token-classification GECToR model, not a generative rewriter. It predicts one of 776 edit labels per token, including agreement, verb forms, punctuation, case, hyphenation, and word-joining edits. The published runner uses ONNX Runtime and a Hugging Face Tokenizers WordPiece tokenizer. The model exposes source-range suggestions, which matches Deeper's review-before-apply UX better than replacing the entire string.

The publisher reports (on its own held-out evaluation): 94.0% and 97.8% of planted errors fixed in two different test sets, and a 0.06% wrong-correction rate before the final list of known-error guards. The publisher explicitly notes that its gold set has not been reviewed by a native speaker and has not been measured on learner essays. Treat these as model-card claims, not independently verified Deeper benchmarks.

### English: Proofbird GECToR

Repository: https://huggingface.co/proofbird/gector-bert-en  
Current release observed: `v2.5.2`, Apache-2.0.  
The published `model.onnx` is about 433 MB (fp32). This is too large to add blindly to a keyboard extension: it requires a quantized build and device-level peak-memory testing before adoption. The model has a published int8 derivative in a separate repository, but its exact architecture/revision and licensing need a full audit before it can be selected.

### Integration decision

Do not replace the current model in the iOS target just by changing a download URL. GECToR needs a separate runtime adapter:
- Hugging Face WordPiece tokenization with original character offsets;
- ONNX inputs `input_ids` and `attention_mask`;
- outputs `logits_labels` and `logits_d`;
- per-word edit-label decoding, up to five passes;
- model-specific edit vocabulary, verb-form table, confidence threshold, and apply-side guards;
- range-based suggestions preserving the user's original whitespace and punctuation.

The current Deeper model adapter expects a SentencePiece encoder-decoder contract (`src/tgt/pos/memory`) and is not compatible with GECToR. A separate adapter and tests are required. The GECToR candidates are therefore researched, not yet integrated or bundled.

### Required next gates

1. Download exact pinned files and verify SHA-256, model config, and NOTICE/license files.
2. Run the publisher's reference runner and a Deeper-specific RU/EN regression corpus.
3. Quantize and compare model outputs against fp32 before choosing a deployable artifact.
4. Implement a dedicated Swift WordPiece/GECToR decoder and verify source-range handling.
5. Check extension memory and inference time on a real iPhone; a successful CI build alone is insufficient.
