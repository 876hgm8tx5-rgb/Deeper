# Build Deeper without a local Mac

The repository is built by `.github/workflows/nova-ios.yml` on a GitHub-hosted macOS runner. No Xcode installation or Mac is required on the user's side.

## GitHub Actions

1. Push the updated project to the `main` branch, or use Actions → Build unsigned iOS IPA → Run workflow.
2. CI checks the Xcode toolchain, installs XcodeGen if required, downloads the pinned ONNX + SentencePiece assets, runs the RU/EN model smoke test, and prepares compact pinned offline RU/EN prefix indexes.
3. CI generates the Xcode project, resolves the ONNX Runtime and Swift SentencePiece packages, and builds the app plus keyboard extension for generic iOS device with code signing disabled.
4. CI validates the embedded `.appex`, plist metadata, extension executable and principal class, the three model assets and both compact offline indexes.
5. The unsigned IPA and build log are uploaded as the workflow artifact `Deeper-unsigned-IPA`.

## Install on iPhone

Download the workflow artifact, extract the `.ipa`, and sign it using ESign or Feather with the user's own certificate and provisioning profile. Do not put `.p12` keys, profile passwords or signing secrets in this public repository.

## Proofreading runtime

The correction model is bundled inside the keyboard extension. It is loaded only when the user expands the toolbar and taps the wand. It is released when the correction result is ready and on memory warning. The correction/review/apply flow stays in the extension; the app is not opened for proofreading.

The translation setup screen remains in the containing app because Apple's Translation framework language-pair setup is handled there. This is separate from the offline grammar/spelling flow.

## Verification boundary

The workflow's successful `xcodebuild` and model smoke test confirm CI compilation and model contract, but do not prove that the keyboard fits the memory budget of every iPhone. The extension must be installed and exercised on the target device, including typing, opening the wand, generating a result, using "Ещё", applying, and closing the result panel.
