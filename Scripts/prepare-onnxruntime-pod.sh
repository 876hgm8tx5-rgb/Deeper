#!/usr/bin/env bash
set -euo pipefail

# Rebuild the official ONNX Runtime C pod locally from Microsoft's NuGet
# package. This avoids download.onnxruntime.ai, whose CDN currently presents
# a TLS certificate that does not match that hostname.
VERSION="1.24.2"
PACKAGE_ID="microsoft.ml.onnxruntime"
BASE_URL="https://api.nuget.org/v3-flatcontainer/${PACKAGE_ID}/${VERSION}"
PACKAGE_FILE="/tmp/${PACKAGE_ID}.${VERSION}.nupkg"
HASH_FILE="${PACKAGE_FILE}.sha512"
XCFRAMEWORK_ZIP="/tmp/onnxruntime-${VERSION}.xcframework.zip"
POD_DIR="Vendor/onnxruntime-c"
PODSPEC_URL="https://cdn.cocoapods.org/Specs/3/a/a/onnxruntime-c/${VERSION}/onnxruntime-c.podspec.json"

mkdir -p "$POD_DIR"

echo "Downloading Microsoft.ML.OnnxRuntime ${VERSION} from NuGet..."
# Prefer the V3 flat-container endpoint. If that package URL returns 404,
# use NuGet's official V2 package endpoint as a fallback.
if ! curl --fail --location --retry 3 --retry-delay 2 --retry-connrefused \
  "$BASE_URL/${PACKAGE_ID}.${VERSION}.nupkg" -o "$PACKAGE_FILE"; then
  echo "NuGet V3 package URL failed; falling back to NuGet V2..."
  rm -f "$PACKAGE_FILE"
  curl --fail --location --retry 3 --retry-delay 2 --retry-connrefused \
    "https://www.nuget.org/api/v2/package/Microsoft.ML.OnnxRuntime/${VERSION}" \
    -o "$PACKAGE_FILE"
fi
test -s "$PACKAGE_FILE" || { echo "ERROR: NuGet package download is empty."; exit 1; }

echo "Retrieving the official NuGet SHA-512 from NuGet V2 OData metadata..."
METADATA_FILE="/tmp/${PACKAGE_ID}.${VERSION}.odata.xml"
curl --fail --location --retry 3 --retry-delay 2 --retry-connrefused \
  "https://www.nuget.org/api/v2/Packages(Id='Microsoft.ML.OnnxRuntime',Version='${VERSION}')" \
  -o "$METADATA_FILE"

python3 - "$METADATA_FILE" "$HASH_FILE" <<'PY'
import pathlib
import sys
import xml.etree.ElementTree as ET

root = ET.parse(sys.argv[1]).getroot()
properties = next((node for node in root.iter() if node.tag.endswith("properties")), None)
if properties is None:
    raise SystemExit("NuGet V2 response has no package properties element.")

values = {}
for node in properties:
    values[node.tag.rsplit("}", 1)[-1]] = node.text or ""

algorithm = values.get("PackageHashAlgorithm")
package_hash = values.get("PackageHash")
if algorithm != "SHA512" or not package_hash:
    raise SystemExit(
        f"NuGet V2 did not provide the expected SHA512 package hash "
        f"(algorithm={algorithm!r}, hash_present={bool(package_hash)})."
    )

pathlib.Path(sys.argv[2]).write_text(package_hash + "\n", encoding="ascii")
print("Official NuGet SHA-512 metadata retrieved.")
PY

echo "Verifying NuGet package SHA-512..."
EXPECTED_SHA512="$(tr -d '\r\n ' < "$HASH_FILE")"
ACTUAL_SHA512="$(openssl dgst -sha512 -binary "$PACKAGE_FILE" | base64 | tr -d '\r\n')"
if [[ -z "$EXPECTED_SHA512" || "$ACTUAL_SHA512" != "$EXPECTED_SHA512" ]]; then
  echo "ERROR: Microsoft NuGet package SHA-512 verification failed."
  echo "Expected: $EXPECTED_SHA512"
  echo "Actual:   $ACTUAL_SHA512"
  exit 1
fi
echo "NuGet package SHA-512 verified."

echo "Checking that the package contains the iOS XCFramework..."
if ! unzip -Z1 "$PACKAGE_FILE" | grep -Fxq 'runtimes/ios/native/onnxruntime.xcframework.zip'; then
  echo "ERROR: NuGet package does not contain the expected iOS XCFramework."
  unzip -Z1 "$PACKAGE_FILE" | grep -E 'onnxruntime.*xcframework|runtimes/ios' | head -n 40 || true
  exit 1
fi
unzip -p "$PACKAGE_FILE" 'runtimes/ios/native/onnxruntime.xcframework.zip' > "$XCFRAMEWORK_ZIP"
unzip -p "$PACKAGE_FILE" 'LICENSE' > "$POD_DIR/LICENSE"
rm -rf "$POD_DIR/onnxruntime.xcframework"
unzip -q "$XCFRAMEWORK_ZIP" -d "$POD_DIR"

FRAMEWORK_HEADERS="$POD_DIR/onnxruntime.xcframework/ios-arm64/onnxruntime.framework/Headers"
if [[ ! -d "$FRAMEWORK_HEADERS" ]]; then
  echo "ERROR: iOS arm64 ONNX Runtime framework headers are missing."
  find "$POD_DIR/onnxruntime.xcframework" -maxdepth 5 -type d -print
  exit 1
fi
mkdir -p "$POD_DIR/Headers"
cp "$FRAMEWORK_HEADERS"/*.h "$POD_DIR/Headers/"
test -s "$POD_DIR/Headers/onnxruntime_c_api.h" || {
  echo "ERROR: ONNX Runtime C API header (onnxruntime_c_api.h) was not extracted from the official NuGet package."
  echo "Available extracted headers:"
  find "$POD_DIR/Headers" -maxdepth 1 -type f -print | sort
  exit 1
}

echo "Fetching the upstream CocoaPods 1.24.2 podspec..."
curl --fail --location --retry 5 --retry-delay 2 --retry-all-errors \
  "$PODSPEC_URL" -o "$POD_DIR/onnxruntime-c.upstream.podspec.json"

echo "Creating a local podspec that points at the verified local XCFramework..."
python3 - "$POD_DIR/onnxruntime-c.upstream.podspec.json" "$POD_DIR/onnxruntime-c.podspec.json" "$VERSION" <<'PY'
import json
import pathlib
import sys

source = pathlib.Path(sys.argv[1])
target = pathlib.Path(sys.argv[2])
expected_version = sys.argv[3]
data = json.loads(source.read_text(encoding="utf-8"))

if str(data.get("version")) != expected_version:
    raise SystemExit(
        f"Unexpected upstream onnxruntime-c pod version: {data.get('version')} "
        f"(expected {expected_version})"
    )

# A :path pod does not fetch the declared source. Keeping the rest of the
# official podspec unchanged preserves its module, build settings and headers.
data["source"] = {"http": "file:///dev/null"}
target.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY

echo "Prepared local onnxruntime-c ${VERSION} pod:"
du -sh "$POD_DIR/onnxruntime.xcframework"
find "$POD_DIR/Headers" -maxdepth 1 -name '*.h' | wc -l
