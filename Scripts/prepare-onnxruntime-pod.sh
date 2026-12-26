#!/usr/bin/env bash
set -euo pipefail

# The extracted official NuGet XCFramework and checksum-verified Objective-C
# sources are cached between CI runs. If complete local pods are present,
# skip NuGet, GitHub raw and CocoaPods CDN downloads entirely.
if [[ -s "Vendor/onnxruntime-c/onnxruntime-c.podspec.json" \
   && -s "Vendor/onnxruntime-c/onnxruntime.xcframework/ios-arm64/onnxruntime.framework/onnxruntime" \
   && -s "Vendor/onnxruntime-c/Headers/onnxruntime_c_api.h" \
   && -s "Vendor/onnxruntime-objc/onnxruntime-objc.podspec.json" \
   && -s "Vendor/onnxruntime-objc/objectivec/ort_session.mm" ]]; then
  echo "Verified ONNX Runtime local pods restored from CI cache; skipping all source downloads."
  exit 0
fi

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

echo "Retrieving the official NuGet SHA-512 from V3 registration metadata..."
REGISTRATION_FILE="/tmp/${PACKAGE_ID}.${VERSION}.registration.json"
CATALOG_FILE="/tmp/${PACKAGE_ID}.${VERSION}.catalog.json"
REGISTRATION_URL="https://api.nuget.org/v3/registration5-gz-semver2/${PACKAGE_ID}/${VERSION}.json"
curl --fail --location --retry 4 --retry-delay 2 --retry-connrefused --compressed \
  "$REGISTRATION_URL" -o "$REGISTRATION_FILE"

CATALOG_URL="$(python3 - "$REGISTRATION_FILE" <<'PY'
import json
import pathlib
import sys

data = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
url = data.get("catalogEntry")
if not isinstance(url, str) or not url.startswith("https://api.nuget.org/"):
    raise SystemExit("NuGet registration metadata has no trusted catalogEntry URL.")
print(url)
PY
)"
curl --fail --location --retry 4 --retry-delay 2 --retry-connrefused \
  "$CATALOG_URL" -o "$CATALOG_FILE"

python3 - "$CATALOG_FILE" "$HASH_FILE" <<'PY'
import base64
import json
import pathlib
import sys

data = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
algorithm = data.get("packageHashAlgorithm")
package_hash = data.get("packageHash")
if algorithm != "SHA512" or not isinstance(package_hash, str):
    raise SystemExit(
        f"NuGet catalog did not provide the expected SHA512 package hash "
        f"(algorithm={algorithm!r}, hash_present={bool(package_hash)})."
    )
try:
    decoded = base64.b64decode(package_hash, validate=True)
except Exception as exc:
    raise SystemExit(f"NuGet catalog SHA-512 hash is not valid base64: {exc}")
if len(decoded) != 64:
    raise SystemExit("NuGet catalog SHA-512 hash is not 64 bytes.")
pathlib.Path(sys.argv[2]).write_text(package_hash + "\n", encoding="ascii")
print("Official NuGet V3 catalog SHA-512 metadata retrieved.")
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

 
# Build the Objective-C wrapper pod from Microsoft's immutable ONNX Runtime
# source commit. Its CocoaPods binary archive host has the same broken TLS
# certificate as the C pod archive host, so fetch only the pod's source files
# directly from raw.githubusercontent.com and verify each Git blob SHA-1.
OBJC_VERSION="1.24.2"
OBJC_SOURCE_COMMIT="058787ceead760166e3c50a0a4cba8a833a6f53f"
OBJC_POD_DIR="Vendor/onnxruntime-objc"
OBJC_RAW_BASE="https://raw.githubusercontent.com/microsoft/onnxruntime/${OBJC_SOURCE_COMMIT}"
OBJC_PODSPEC_URL="https://cdn.cocoapods.org/Specs/8/2/b/onnxruntime-objc/${OBJC_VERSION}/onnxruntime-objc.podspec.json"

mkdir -p "$OBJC_POD_DIR"

download_verified_ort_source() {
  local relative_path="$1"
  local expected_git_sha="$2"
  local destination="$OBJC_POD_DIR/$relative_path"

  mkdir -p "$(dirname "$destination")"
  curl --fail --location --retry 4 --retry-delay 2 --retry-all-errors \
    --connect-timeout 20 --max-time 90 \
    "$OBJC_RAW_BASE/$relative_path" -o "$destination"

  python3 - "$destination" "$expected_git_sha" <<'PY'
import hashlib
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
payload = path.read_bytes()
header = b"blob " + str(len(payload)).encode("ascii") + b"\0"
actual = hashlib.sha1(header + payload).hexdigest()
expected = sys.argv[2]
if actual != expected:
    raise SystemExit(
        f"Git blob verification failed for {path}: expected {expected}, got {actual}"
    )
PY
}

echo "Downloading pinned ONNX Runtime Objective-C wrapper sources..."
while IFS='|' read -r relative_path expected_git_sha; do
  download_verified_ort_source "$relative_path" "$expected_git_sha"
done <<'ORT_OBJC_FILES'
LICENSE|48bc6bb4996ac924359e8e28b9ae88970e5ed3fc
objectivec/assert_arc_enabled.mm|9aa0badb985180900490314fc894bad44f88be5e
objectivec/cxx_api.h|b57c865a92bc5dae49da8720fb5f9a8450146f37
objectivec/cxx_utils.h|0b3666d3a299deabaa01e283ac6a5a958ac7d907
objectivec/cxx_utils.mm|01d095509b7f08b4427b8e02340a4f3df867c3ba
objectivec/error_utils.h|4df71ce38dfc8228ebba35e57427a6643f0998e7
objectivec/error_utils.mm|e8d4d5bb365c97feedc11a8009e00d139eb24968
objectivec/include/onnxruntime.h|c7bfe6ff926c9ae0b9ee175302f064d3e6d324a3
objectivec/include/ort_coreml_execution_provider.h|41d15aa39453ae9e7b78b28a2e0bb0aa46ff0dde
objectivec/include/ort_custom_op_registration.h|8d50b92b7662a7b7167b2db7d6e724e83be7ec6b
objectivec/include/ort_enums.h|61a127f1a4b55a6243a7f9a25e8972b4a4be0983
objectivec/include/ort_env.h|67db76668b3bb412550195b9b901053ec304a96d
objectivec/include/ort_session.h|1b0c47de22aafec0b99381f4b1c265d2428d85f4
objectivec/include/ort_value.h|641c15ba69d2d7583cd524848d538027dcd0fa75
objectivec/include/ort_xnnpack_execution_provider.h|489fd4351daecbefa0bab54c98c353603b65f92e
objectivec/ort_coreml_execution_provider.mm|0c790a91fb8b9bd96d06262f1d21684b53052be3
objectivec/ort_enums.mm|5fcbe34e5e8a4ef73eb2bc8fb0b75cbdb8b58abf
objectivec/ort_enums_internal.h|f1470d7ae6dbe9b7b5e6158026ad6d8afda90c86
objectivec/ort_env.mm|7043785563df567faa6d5a5a36751991149f5938
objectivec/ort_env_internal.h|32df9bb654ddc2cae5a77f2c0ba70a6be8bf215c
objectivec/ort_session.mm|3dcc88f1ebd5b2d067a1878b29d6fe86ab049f85
objectivec/ort_session_internal.h|c250264ee19990d7af314bad7f5b6a63408dcb75
objectivec/ort_value.mm|c61a7ea8092373cdaa003aca7d08ebbe71ea7805
objectivec/ort_value_internal.h|6bc2e9b59309aa11084df713a97bdc2c087ac720
objectivec/ort_xnnpack_execution_provider.mm|324974a1cf8667dd72c333ce9514b96bc6e5678d
ORT_OBJC_FILES

echo "Fetching and localizing the upstream Objective-C CocoaPods specification..."
curl --fail --location --retry 5 --retry-delay 2 --retry-all-errors \
  "$OBJC_PODSPEC_URL" -o "$OBJC_POD_DIR/onnxruntime-objc.upstream.podspec.json"

python3 - "$OBJC_POD_DIR/onnxruntime-objc.upstream.podspec.json" "$OBJC_POD_DIR/onnxruntime-objc.podspec.json" "$OBJC_VERSION" <<'PY'
import json
import pathlib
import sys

source = pathlib.Path(sys.argv[1])
target = pathlib.Path(sys.argv[2])
expected_version = sys.argv[3]
data = json.loads(source.read_text(encoding="utf-8"))

if data.get("name") != "onnxruntime-objc" or str(data.get("version")) != expected_version:
    raise SystemExit(
        f"Unexpected upstream Objective-C pod identity: "
        f"{data.get('name')} {data.get('version')}"
    )

# The local pod carries official source files pinned to a verified upstream
# commit. Do not fetch the broken download.onnxruntime.ai binary archive.
data["source"] = {"http": "file:///dev/null"}
# This app does not build the upstream pod's unit-test subspec.
data.pop("testspecs", None)
target.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY

test -s "$OBJC_POD_DIR/objectivec/include/onnxruntime.h"
test -s "$OBJC_POD_DIR/objectivec/ort_session.mm"
test -s "$OBJC_POD_DIR/LICENSE"
echo "Prepared local onnxruntime-objc ${OBJC_VERSION} pod from ${OBJC_SOURCE_COMMIT}."
