#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="PrivacyGuard"
BIN_NAME="PrivacyGuard"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
ICON_DIR="$ROOT_DIR/Resources/Icons"

if [[ "${1:-}" == "--regen-icons" ]] || [[ ! -f "$ICON_DIR/AppIcon.icns" ]] || [[ ! -f "$ICON_DIR/menubar_active@2x.png" ]]; then
    echo "==> Generating macOS icons..."
    swift "$ROOT_DIR/Scripts/generate_icons.swift" "$ICON_DIR"
fi

SDK_PATH="$(xcrun --show-sdk-path)"
echo "==> Compiling Swift sources with SDK: $SDK_PATH"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

SWIFT_FILES=()
while IFS= read -r file; do
    SWIFT_FILES+=("$file")
done < <(find "$ROOT_DIR/Sources" -name '*.swift' | sort)

swiftc \
    -target arm64-apple-macosx13.0 \
    -swift-version 5 \
    -O \
    -sdk "$SDK_PATH" \
    -framework AppKit \
    -framework SwiftUI \
    -framework Foundation \
    -framework CryptoKit \
    -framework ServiceManagement \
    "${SWIFT_FILES[@]}" \
    -o "$APP_BUNDLE/Contents/MacOS/$BIN_NAME"

cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ICON_DIR/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$ICON_DIR"/menubar_*.png "$APP_BUNDLE/Contents/Resources/"

echo "==> Ad-hoc signing app bundle..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Running self-test..."
"$APP_BUNDLE/Contents/MacOS/$BIN_NAME" --self-test

echo "==> Build succeeded: $APP_BUNDLE"
