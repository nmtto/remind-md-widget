#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="/Applications/remind-md-widget.app"
ARCH="$(uname -m)"
if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk" ]]; then
  SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk"
else
  SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
fi

mkdir -p "$PROJECT_DIR/build"
swiftc -O \
  -sdk "$SDK_PATH" \
  -target "${ARCH}-apple-macosx14.0" \
  -framework AppKit -framework SwiftUI -framework Combine -framework EventKit \
  -o "$PROJECT_DIR/build/MemoWidget" \
  "$PROJECT_DIR/Sources/MemoWidget/"*.swift

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$PROJECT_DIR/build/MemoWidget" "$APP_DIR/Contents/MacOS/MemoWidget"
cp "$PROJECT_DIR/Info.plist" "$APP_DIR/Contents/Info.plist"
codesign --force --deep --sign - "$APP_DIR"
echo "Built and signed $APP_DIR ($ARCH)"
