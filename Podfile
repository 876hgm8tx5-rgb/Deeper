platform :ios, '18.0'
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
