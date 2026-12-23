# Deeper — engineering status

This archive incorporates the following source/workflow corrections based on the supplied GitHub Actions log:

- GitHub Actions runner changed to `macos-26-intel`; the job now fails immediately unless `uname -m` is `x86_64`. This is the build-host architecture only. iOS device binaries remain arm64 as required by Apple.
- XcodeGen resource files are declared as resource-phase sources rather than the unsupported target-level `resources` key observed in the supplied log.
- App display name changed to Deeper; bundle identifiers and App Group were changed consistently to `com.deeperkeyboard...` / `group.com.deeperkeyboard.shared`; URL scheme changed to `deeperkeyboard`.
- ONNX Swift package URL uses the canonical `.git` clone URL.

## Not verified

This is not a verified working IPA. No Xcode/iOS SDK is available in this execution environment, so this archive has not been type-checked or built with `xcodebuild`. The previous run failed resolving the Microsoft ONNX Swift package; changing the URL suffix does not prove that the remote repository is cloneable from GitHub Actions. The previous ONNX smoke test also left a known Russian misspelling (`правелно`) uncorrected. The bundled small model therefore does not meet the requested Yandex-like proofreading quality.

Do not distribute this as a release until GitHub Actions resolves dependencies, builds the app/extension, validates model resources, and device tests confirm memory stability and correction quality.
