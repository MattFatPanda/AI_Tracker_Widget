#!/bin/bash
# Builds "AI Usage Tracker.app" (menu bar app + desktop widget) with the Xcode
# Command Line Tools only, signs it ad hoc, and optionally installs it.
#   ./build.sh            build into ./build
#   ./build.sh install    build, copy to /Applications and launch
set -euo pipefail
cd "$(dirname "$0")"

ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macos14.0"
# Build against the SDK matching the running macOS: a widget built with a newer
# SDK starts and then exits straight away on older macOS.
OS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
if [[ -z "${SDK:-}" ]]; then
  SDK="$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX"${OS_MAJOR}".*.sdk 2>/dev/null | sort -V | tail -1)"
  [[ -n "$SDK" ]] || SDK="$(xcrun --show-sdk-path)"
fi
echo "Using SDK $SDK"
# Build outside the project: iCloud-synced folders (like ~/Documents) add Finder
# attributes to bundles, which codesign rejects.
BUILD_DIR="${BUILD_DIR:-$HOME/Library/Caches/AIUsageWidget-build}"
APP="$BUILD_DIR/AI Usage Tracker.app"
APPEX="$APP/Contents/PlugIns/AIUsageWidget.appex"
# Use the first "Apple Development" certificate if there is one. macOS won't
# show ad-hoc-signed widgets in the gallery, so ad hoc ("-") is only a fallback.
if [[ -z "${SIGN_ID:-}" ]]; then
  SIGN_ID="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')"
  SIGN_ID="${SIGN_ID:--}"
fi
[[ "$SIGN_ID" == "-" ]] && echo "warning: no Apple Development certificate found; signing ad hoc (widget won't appear in the gallery)" >&2
SWIFTC=(xcrun swiftc -sdk "$SDK" -target "$TARGET" -swift-version 5 -O -parse-as-library)

rm -rf "$BUILD_DIR"
mkdir -p "$APP/Contents/MacOS" "$APPEX/Contents/MacOS"

echo "Compiling app…"
"${SWIFTC[@]}" Sources/Shared/*.swift Sources/App/*.swift -o "$APP/Contents/MacOS/AIUsage"

echo "Compiling widget…"
"${SWIFTC[@]}" -application-extension -Xlinker -e -Xlinker _NSExtensionMain \
  Sources/Shared/*.swift Sources/Widget/*.swift \
  -o "$APPEX/Contents/MacOS/AIUsageWidget"

mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/App-Info.plist "$APP/Contents/Info.plist"
cp Resources/Widget-Info.plist "$APPEX/Contents/Info.plist"

xattr -cr "$APP"
echo "Signing ($SIGN_ID)…"
codesign --force --options runtime --timestamp=none --sign "$SIGN_ID" --entitlements Resources/Widget.entitlements "$APPEX"
codesign --force --options runtime --timestamp=none --sign "$SIGN_ID" "$APP"
codesign --verify --deep --strict "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
  pkill -x AIUsage 2>/dev/null || true
  rm -rf "/Applications/AI Usage.app"   # pre-rename install
  rm -rf "/Applications/AI Usage Tracker.app"
  cp -R "$APP" /Applications/
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/AI Usage Tracker.app"
  open "/Applications/AI Usage Tracker.app"
  echo "Installed and launched /Applications/AI Usage Tracker.app"
fi
