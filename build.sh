#!/bin/bash
# Build Pomodoro.app with the Command Line Tools toolchain (no Xcode required).
set -euo pipefail
cd "$(dirname "$0")"

APP=build/Pomodoro.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc \
  -sdk "$(xcrun --show-sdk-path)" \
  -target arm64-apple-macosx13.0 \
  -O \
  -framework AppKit \
  -framework UserNotifications \
  -o "$APP/Contents/MacOS/Pomodoro" \
  Sources/*.swift

cp Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

codesign --force --deep --sign - "$APP"

echo "Built $APP"
