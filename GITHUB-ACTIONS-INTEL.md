# GitHub runner note

Use the current `.github/workflows/nova-ios.yml`, which targets `macos-26`. Do not switch to deprecated Intel runner labels. The runner resolves Xcode packages, downloads and smoke-tests the pinned ONNX model assets, builds the app and keyboard extension, validates the extension bundle, and uploads an unsigned IPA.
