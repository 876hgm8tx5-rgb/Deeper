# ONNX Runtime dependency migration

The failing CI step was `xcodebuild -resolvePackageDependencies`, which tried to
clone `microsoft/onnxruntime-swift-package-manager` and failed with GitHub's
`could not read Username` response. This package is no longer reliably
available to anonymous CI clones.

The extension now consumes Microsoft's published iOS Objective-C API through
`onnxruntime-objc` CocoaPod (pinned to 1.24.2) and exposes its headers to Swift
through `KeyboardExtension/ONNXRuntime-Bridging-Header.h`. This is the install
path documented by ONNX Runtime for iOS. `swift-sentencepiece` remains a Swift
package because its repository resolved successfully in the supplied log.

CI now runs `pod install`, resolves the remaining Swift package, and builds the
CocoaPods-generated `Deeper.xcworkspace` rather than the bare Xcode project.

This change addresses the exact dependency-fetch failure. It is not a claim that
an Xcode build or device test has passed; that can only be confirmed by running
the updated GitHub Actions workflow. The ONNX model's Russian correction
quality is a separate issue and is not improved by changing the runtime package.
