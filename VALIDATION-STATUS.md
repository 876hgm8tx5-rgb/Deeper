# Validation status — 2026-12-23

## Passed in the available workspace

- Swift parser accepted every `.swift` source (`swiftc -frontend -parse`).
- 24 local Russian/English deterministic grammar-rule tests passed.
- Python smoke-test script passed `py_compile`.
- Model download script and project generator passed `bash -n`.
- GitHub Actions workflow YAML parsed and the `macos-26` build job was found.
- Application and keyboard-extension Info.plist and entitlement files parsed with Python plistlib.
- Keyboard-extension source contains no runtime HTTP/URLSession/network client references.
- ZIP packaging integrity test passed.

## Not run in this workspace

- ONNX model inference: the model assets are intentionally downloaded by CI from the pinned Hugging Face revision; they were not present in this workspace.
- Xcode type-check/build: this workspace does not contain Xcode or the iOS SDK.
- Installation and memory profiling on a physical iPhone.

Do not treat the archive as a verified release until the GitHub Actions workflow passes its ONNX RU/EN smoke test and Xcode build, and the resulting IPA is exercised on the target iPhone.
