# Deeper — RU / EN offline iOS keyboard

Deeper is a native iOS custom keyboard with Russian and English layouts. It targets iOS 18+ and is built in GitHub Actions on a macOS runner; a Mac is not required on the user's side.

## Required keyboard flow

1. Tap the four-square button in the top toolbar. The toolbar expands horizontally in place; the keyboard and suggestion strip remain visible.
2. Tap the magic wand. Deeper reads the text context exposed by `UITextDocumentProxy` and runs the local correction model inside the keyboard extension.
3. The keyboard switches to an in-keyboard review screen. Changed tokens are highlighted. `Ещё` reruns the local pass; `Применить` replaces the captured text in the original field; close returns to typing.
4. Proofreading is manual. No model runs on each keystroke, no text is sent to a server, and no cloud assistant is used.

## Offline proofreading engines

Deeper uses separate open-licensed engines for the two languages.

### Russian

- Model: [davnozdubv/sage-ru-dictation-onnx](https://huggingface.co/davnozdubv/sage-ru-dictation-onnx), pinned to revision `918d6950a22b3678e646ae13c79b10b528587535`.
- License: MIT; derived from [ai-forever/sage-fredt5-distilled-95m](https://huggingface.co/ai-forever/sage-fredt5-distilled-95m).
- Runtime: ONNX encoder + autoregressive decoder, with the bundled tokenizer loaded locally through Hugging Face's Swift `Tokenizers` package.
- The decoder's final vocabulary projection is dynamically quantized to INT8. The output-projection node `/lm_head/MatMul` is the only additional quantization target. CI tests both the original and quantized decoder; the quantized decoder is about 77.7 MB instead of 154.8 MB.
- A conservative word-level guard rejects content insertions/deletions and unrelated word substitutions. Punctuation, capitalization, spelling fixes, and close inflection changes can be accepted.

### English

- Model: [Loke-60000/gl-keyboard-correction](https://huggingface.co/Loke-60000/gl-keyboard-correction), pinned to revision `2d98b65b6420b9ab8ddf1ae240ac6857f928bdb7`.
- License: Apache-2.0.
- Runtime: int8 ONNX encoder/decoder and SentencePiece tokenizer, about 27 MB total.

Both models are downloaded by GitHub Actions at build time and bundled into the keyboard extension. There is no model download at runtime. ONNX sessions are created lazily after the user taps the wand, use one intra-op thread and conservative memory options, and are released after a correction result is produced. An iOS memory warning also releases the sessions.

CI smoke tests include these Russian examples:

- `привет подскажи пожалуста во сколько мы сигодня сазвонимся` → `Привет! Подскажи, пожалуйста, во сколько мы сегодня созвонимся?`
- `я незнаю как правелно написать это предложение` → `Я не знаю, как правильно написать это предложение.`
- A clean sentence is expected to remain unchanged.

The Russian model was trained for dictation correction, not as a general-purpose rewriting model. The conservative guard reduces unwanted edits, but its output still requires review. Model-card performance numbers are not iPhone benchmarks. The extension must be tested on the target iPhone for peak memory and inference duration.

## Other keyboard functions

- Russian and English layouts.
- Word suggestions use on-device spell completions and the supplementary keyboard lexicon. Suggestions are local; there is no T9 and no silent automatic replacement.
- Clipboard snippets are stored locally in the App Group. iOS does not provide third-party keyboards with unrestricted clipboard history.
- Offline translation uses Apple's Translation framework. Language models must first be prepared in the Deeper app; after preparation, translation runs on-device.
- Deeper does not bundle Yandex binaries, dictionaries, or Yandex services.

## Build without a Mac

1. Push the project to the `main` branch on GitHub.
2. Open **Actions → Build unsigned iOS IPA** and run the workflow.
3. CI downloads the pinned RU and EN assets, tests both correction engines, generates the Xcode project, resolves CocoaPods and Swift packages, builds the app and keyboard extension, validates both model bundles, and uploads an unsigned IPA.
4. Download the artifact and sign the IPA with ESign or Feather using your own certificate and provisioning profile.

The current CI workflow uses a GitHub-hosted Intel `macos-26` runner, XcodeGen, ONNX Runtime, Swift SentencePiece, and Hugging Face Swift Tokenizers. No signing credentials are stored in the repository.

## Important iOS limits

A custom keyboard is a separate process. Apple documents that it has a device-dependent memory limit and that iOS terminates the extension if it exceeds the limit. `UITextDocumentProxy` provides the text context around the insertion point, not unrestricted access to the host app's entire document. See:

- https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard
- https://developer.apple.com/documentation/uikit/handling-text-interactions-in-custom-keyboards

A successful cloud build is not proof of stable operation on every iPhone. The resulting IPA still needs installation, keyboard activation, repeated proofreading, translation, and memory testing on the target device.
