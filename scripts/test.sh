#!/bin/bash
# Builds the app and runs ChoraTests against it, without launching Chora or
# touching real calendars. Screenshots of real views go to the folder given.
#
#   scripts/test.sh [screenshot-folder]
set -euo pipefail
cd "$(dirname "$0")/.."

DERIVED="${CHORA_TEST_BUILD:-$HOME/Library/Caches/chora-tests-dd}"
PRODUCTS="$DERIVED/Build/Products/Debug"
APP="$PRODUCTS/Chora.app/Contents"
BUNDLE="$DERIVED/ChoraTests.xctest"
LOG="$DERIVED/build.log"
PLATFORM="$(xcrun --sdk macosx --show-sdk-platform-path)/Developer"
mkdir -p "$DERIVED"

echo "Building Chora..."
if ! xcodebuild -project boringNotch.xcodeproj -scheme boringNotch -configuration Debug \
    -derivedDataPath "$DERIVED" -destination 'platform=macOS,arch=arm64' \
    CURRENT_PROJECT_VERSION=99999 build >"$LOG" 2>&1; then
    grep -E "error:|BUILD FAILED" "$LOG" | sort -u | head -20
    echo "Build log: $LOG"
    exit 1
fi

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS"
cat >"$BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.chora.tests</string>
<key>CFBundleExecutable</key><string>ChoraTests</string>
<key>CFBundlePackageType</key><string>BNDL</string>
</dict></plist>
PLIST
xcrun --sdk macosx swiftc ChoraTests/*.swift -module-name ChoraTests -parse-as-library -swift-version 5 \
    -target arm64-apple-macos14.0 -emit-library -Xlinker -bundle -o "$BUNDLE/Contents/MacOS/ChoraTests" \
    -I "$PRODUCTS" -F "$PRODUCTS" -F "$PRODUCTS/PackageFrameworks" \
    -I "$PLATFORM/usr/lib" -L "$PLATFORM/usr/lib" -F "$PLATFORM/Library/Frameworks" \
    "$APP/MacOS/Chora.debug.dylib" \
    -Xlinker -rpath -Xlinker "$APP/MacOS" -Xlinker -rpath -Xlinker "$APP/Frameworks"

if [ $# -gt 0 ]; then
    mkdir -p "$1"
    CHORA_SHOTS="$(cd "$1" && pwd)"
    export CHORA_SHOTS
fi
xcrun xctest "$BUNDLE"
