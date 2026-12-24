# Deeper — RU / EN offline iOS keyboard

NOVA is a native iOS custom keyboard with Russian and English layouts. This project targets iOS 18+ and is built in GitHub Actions on a macOS runner; a Mac is not required on the user's side.

## Required user flow

1. In the keyboard toolbar, tap the four-square button. The tool capsule expands in the same toolbar; no additional toolbar row is inserted.
2. Tap the magic wand. NOVA reads the text context exposed by `UITextDocumentProxy` and runs the RU/EN correction model locally inside the keyboard extension.
3. The keyboard switches to an in-keyboard `Исправить` review screen. Changed tokens are highlighted. `Ещё` reruns the local pass; `Применить` replaces the captured selected text or captured context in the original field; close returns to the keyboard.
4. No proofreading text is sent to the containing app, a network endpoint, or a cloud model. The correction model is only invoked on manual tap, never per keystroke.

## Offline proofreading engine

The extension bundles the `Loke-60000/gl-keyboard-correction` model, pinned to revision `2d98b65b6420b9ab8ddf1ae240ac6857f928bdb7`. It is a 13.5M-parameter int8 ONNX spelling/sentence-correction model (about 27 MB for encoder and decoder together) supporting Russian and English. The model uses SentencePiece and a fixed 96-token sequence. CI downloads the three model assets at build time and packages them in the extension:

- `gec-encoder-int8.onnx`
- `gec-decoder-int8.onnx`
- `spm.model`

The phone does not download these assets at runtime. ONNX sessions are created lazily after the user taps the wand, use one intra-op thread with conservative memory options, and are released after a correction result is produced. An iOS memory warning also releases the sessions. The extension includes local rule-based safeguards and `UITextChecker` spelling suggestions as a fallback if the ONNX assets or runtime are unavailable.

The model card reports 25 ms per sentence on two CPU threads, but those measurements are from Android/JVM; the model author estimates phones can be 3–5x slower. This is not a measured iPhone benchmark and is not a promise of YandexGPT-level rewriting. The model's own instructions say to run it after a sentence is committed, not per keystroke. Sources: https://huggingface.co/Loke-60000/gl-keyboard-correction

License: Apache-2.0. The model license notice is included in `KeyboardExtension/Resources/Proofreader/MODEL-LICENSE.txt`.

## Other keyboard functions

- RU and EN layouts.
- RU/EN word suggestions combine iOS on-device spell completions, the supplementary keyboard lexicon, compact bundled frequency-ranked offline prefix indexes, and locally learned words/word pairs. The current language index loads only after the keyboard appears and the user types a two-character prefix. No automatic T9 or silent autocorrection.
- The extension bundles compact RU/EN indexes derived from 60,000 frequency-ranked entries per language. Each two-character prefix retains at most 16 candidates. Source and CC BY-SA 4.0 attribution are recorded in KeyboardExtension/Resources/Dictionary/NOTICE.md.
- Clipboard snippets stored locally in the App Group; iOS does not provide third-party keyboards with unrestricted clipboard history.
- Offline translation uses Apple's Translation framework; language models must first be prepared in the NOVA app. The proofreading flow itself does not open the containing app.

## Build without a Mac

1. Push or upload the project to the `main` branch of GitHub.
2. Open **Actions → Build unsigned iOS IPA** and run the workflow.
3. The workflow downloads the pinned ONNX assets, runs the RU/EN ONNX smoke test, tests and prepares compact offline RU/EN prefix indexes, generates the Xcode project, resolves Swift packages, builds the iOS app and keyboard extension with Xcode, validates the `.appex`, principal class, model files and prefix indexes, and uploads an unsigned IPA artifact.
4. Download the artifact and sign the IPA with ESign or Feather using the user's own certificate and provisioning profile.

The current CI workflow uses a GitHub-hosted Intel `macos-26` runner, XcodeGen, ONNX Runtime Swift package, and Swift SentencePiece package. It creates bounded prefix indexes from a pinned immutable word-frequency snapshot at build time; the installed keyboard loads only the active language index on demand. No signing credentials are stored in the repository.

## Important iOS limits

A custom keyboard is a separate process. Apple documents that it has a memory limit and that iOS terminates the extension if it exceeds the limit; the exact limit varies by device. `UITextDocumentProxy` provides the text context around the insertion point, not unrestricted access to the host app's entire document. See:

- https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard
- https://developer.apple.com/documentation/uikit/handling-text-interactions-in-custom-keyboards

The project must be validated on the target iPhone after CI compilation. Static Swift parsing and a successful cloud build are not substitutes for on-device memory/runtime testing.
