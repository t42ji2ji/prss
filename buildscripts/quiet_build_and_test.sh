#!/bin/bash
set -euo pipefail

# This script is for checking that the Mac target builds and that tests pass.
# Note: depends on xcbeautify: <https://github.com/cpisciotta/xcbeautify>

# === CONFIGURABLE VARIABLES ===
PROJECT_PATH="NetNewsWire.xcodeproj"
SCHEME_MAC="NetNewsWire"
DESTINATION_MAC="platform=macOS,arch=arm64"

echo "🛠 Building macOS target..."
xcodebuild \
  -project "$PROJECT_PATH" \
  -scheme "$SCHEME_MAC" \
  -destination "$DESTINATION_MAC" \
  clean build | xcbeautify --quiet

echo "✅ Builds completed."

echo "🧪 Running tests for macOS target..."
OS_ACTIVITY_MODE=disable xcodebuild \
  -project "$PROJECT_PATH" \
  -scheme "$SCHEME_MAC" \
  -destination "$DESTINATION_MAC" \
  test 2>&1 | xcbeautify --quiet | sed '/CoreData/d;/persistence/d'

echo "🎉 All builds and tests completed successfully."
