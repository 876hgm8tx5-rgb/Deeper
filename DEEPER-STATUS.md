# Deeper — engineering status

## Latest CI corrections

- The build now uses the standard `macos-26` Apple Silicon runner. iOS device builds still target the normal iOS architecture selected by Xcode; the macOS host architecture does not change the iPhone app architecture.
- XcodeGen is installed from Homebrew's prebuilt Apple Silicon bottle instead of being compiled from source on every run. The previous run spent 430 seconds compiling XcodeGen before the model download even began.
- Model downloads now use the official `huggingface_hub` client with Xet support, pinned to immutable revision `2d98b65b6420b9ab8ddf1ae240ac6857f928bdb7`, rather than the failing `curl` redirect path.
- The Hugging Face Hub/Xet cache is restored and saved by GitHub Actions, including when a later build stage fails.
- Added the previously missing `requirements-smoke.txt`, which is required by the workflow's Python cache setup and installs the ONNX, SentencePiece and Hugging Face smoke-test dependencies.
- The model smoke test runs before Xcode project generation and iOS compilation.

## Verification boundary

The prior CI run failed in the first model download with HTTP 504. It did not reach Python model inference, XcodeGen project generation, CocoaPods, Swift package resolution, or `xcodebuild`. The updated workflow removes the known long source-build step and replaces the failing downloader, but this commit itself is not a verified IPA.

The small offline model is not YandexGPT and will not reproduce its generative quality exactly. A previous local smoke test corrected `незнаю` but left `правелно` unchanged. The model's Russian correction quality therefore still requires improvement and evaluation on real examples.

Do not distribute as a release until GitHub Actions completes the ONNX smoke test, resolves all iOS dependencies, builds the host app and keyboard extension, validates the bundled model files, and the keyboard has been tested on the target iPhone.
