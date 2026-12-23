platform :ios, '18.0'
use_frameworks!

# The keyboard extension is embedded in the Deeper host application.
# CocoaPods must see the host target and the embedded extension in the
# same target hierarchy so it can resolve the extension's host relationship.
target 'Deeper' do
  target 'DeeperKeyboardExtension' do
    pod 'onnxruntime-objc', '= 1.24.2'
  end
end
