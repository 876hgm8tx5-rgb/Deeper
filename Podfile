platform :ios, '18.0'
use_frameworks!

# The ONNX Runtime upstream archive host currently serves a mismatched TLS
# certificate. The workflow prepares the exact same 1.24.2 iOS XCFramework
# from Microsoft's signed NuGet package and exposes it as this local pod.
target 'Deeper' do
  target 'DeeperKeyboardExtension' do
    pod 'onnxruntime-c', :path => 'Vendor/onnxruntime-c'
    pod 'onnxruntime-objc', '= 1.24.2'
  end
end
