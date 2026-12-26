platform :ios, '18.0'

# XcodeGen creates this project immediately before `pod install`. Pin the
# project explicitly: CocoaPods otherwise fails to auto-discover it in CI.
project 'Deeper.xcodeproj'
use_frameworks!

# Both ONNX Runtime components are prepared locally from pinned Microsoft
# sources because download.onnxruntime.ai currently serves a mismatched TLS
# certificate. The C XCFramework is taken from the signed NuGet package;
# the Objective-C wrapper is fetched from a verified upstream Git commit.
target 'Deeper' do
  target 'DeeperKeyboardExtension' do
    pod 'onnxruntime-c', :path => 'Vendor/onnxruntime-c'
    pod 'onnxruntime-objc', :path => 'Vendor/onnxruntime-objc'
  end
end
