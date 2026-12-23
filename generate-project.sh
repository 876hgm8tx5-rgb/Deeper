#!/bin/sh
set -eu
command -v xcodegen >/dev/null 2>&1 || {
  echo "XcodeGen is required. Install it with: brew install xcodegen" >&2
  exit 1
}
"$(dirname "$0")/Scripts/download-proofreader-model.sh"
cd "$(dirname "$0")"
xcodegen generate
