# Offline correction engines for Deeper

## Russian: SAGE / FRED-T5

- Repository: https://huggingface.co/davnozdubv/sage-ru-dictation-onnx
- Pinned revision: `918d6950a22b3678e646ae13c79b10b528587535`
- License: MIT
- Base model: https://huggingface.co/ai-forever/sage-fredt5-distilled-95m
- Runtime files: `encoder_model.int8.onnx`, `decoder_model.int8.onnx`, `tokenizer.json`, `tokenizer_config.json`, `config.json`, `generation_config.json`.

The model is an encoder-decoder Russian dictation correction model. It restores spelling, inflection endings, capitalization, and punctuation. It is not a general-purpose rewriting model; the integration therefore uses a conservative word-level guard that rejects word insertions/deletions and unrelated substitutions.

### Decoder quantization

The original decoder was 154,770,142 bytes. Its final vocabulary projection is a single `/lm_head/MatMul` node. CI applies dynamic unsigned INT8 quantization to that node only:

- Original decoder: 154,770,142 bytes.
- Quantized decoder: 77,726,836 bytes.
- Reduction: 77,043,306 bytes.

The quantized decoder passed the same ONNX Runtime probes as the original. CI verifies both versions before replacing the bundled decoder with the quantized one.

### CI probes

- `привет подскажи пожалуста во сколько мы сигодня сазвонимся` → `Привет! Подскажи, пожалуйста, во сколько мы сегодня созвонимся?`
- `я незнаю как правелно написать это предложение` → `Я не знаю, как правильно написать это предложение.`
- `Я уже подготовил документы, но пока не отправил их.` remains unchanged.

The model was tested with Python ONNX Runtime on the GitHub macOS runner. These are not iPhone performance measurements.

## English: Loke keyboard correction

- Repository: https://huggingface.co/Loke-60000/gl-keyboard-correction
- Pinned revision: `2d98b65b6420b9ab8ddf1ae240ac6857f928bdb7`
- License: Apache-2.0
- Runtime files: `gec-encoder-int8.onnx`, `gec-decoder-int8.onnx`, `spm.model`.
- Model size: 13.5M parameters; encoder/decoder assets about 27 MB total.

This model supports multiple languages, but Deeper uses it for English while the larger SAGE model handles Russian.

## Runtime contract

- The RU SAGE encoder accepts `input_ids` and `attention_mask`; the decoder accepts `decoder_input_ids`, `encoder_hidden_states`, and `encoder_attention_mask`.
- The tokenizer and model configuration are bundled. Swift Tokenizers loads from the local resource directory; it does not download anything from Hugging Face at runtime.
- The English Loke model uses SentencePiece and the model card's fixed 96-token contract.
- Models are loaded lazily only after the manual wand action and unloaded after the review result is generated.
- No proofreading text is sent to the containing app, a network endpoint, or a cloud model.

## Known limitations

The Russian model was trained for dictation correction. It can occasionally alter wording; the guard rejects content insertions/deletions and unrelated word substitutions, but no automated guard can guarantee perfect semantics. All proposed changes remain visible for user review.

Apple documents that custom keyboards run in a separate process with a device-dependent memory limit and are terminated if they exceed it. The target iPhone still needs on-device testing for memory, latency, keyboard activation, and repeated use.
