#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="PrivacyGuard"
VOL_NAME="PrivacyGuard"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
DMG_FINAL="$BUILD_DIR/${APP_NAME}-macOS-arm64.dmg"
DMG_TEMP="$BUILD_DIR/${APP_NAME}-temp.dmg"
STAGING_DIR="$BUILD_DIR/dmg-staging"
BG_IMAGE="$STAGING_DIR/.background/background.png"
DEVICE=""

cleanup() {
    if [[ -n "${DEVICE:-}" ]]; then
        hdiutil detach "$DEVICE" -quiet 2>/dev/null || hdiutil detach "$DEVICE" -force -quiet 2>/dev/null || true
    fi
    rm -rf "$STAGING_DIR" "$DMG_TEMP"
}
trap cleanup EXIT

if [[ "${1:-}" != "--skip-build" ]] || [[ ! -d "$APP_BUNDLE" ]]; then
    echo "==> Building $APP_NAME.app..."
    "$ROOT_DIR/Scripts/build.sh"
fi

echo "==> Preparing DMG staging folder..."
rm -rf "$STAGING_DIR" "$DMG_TEMP" "$DMG_FINAL"
mkdir -p "$STAGING_DIR/.background"

cp -R "$APP_BUNDLE" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

echo "==> Generating Retina DMG background..."
swift "$ROOT_DIR/Scripts/generate_dmg_bg.swift" "$BG_IMAGE"

if [[ -f "$ROOT_DIR/Resources/Icons/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/Icons/AppIcon.icns" "$STAGING_DIR/.VolumeIcon.icns"
fi

echo "==> Creating temporary read-write DMG..."
hdiutil create \
    -srcfolder "$STAGING_DIR" \
    -volname "$VOL_NAME" \
    -size 32m \
    -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" \
    -format UDRW \
    -ov \
    "$DMG_TEMP"

echo "==> Mounting temporary DMG to configure Finder drag-to-install layout..."
MOUNT_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$DMG_TEMP")"
DEVICE="$(echo "$MOUNT_OUT" | awk '/Apple_HFS/ {print $1; exit}')"
MOUNT_DIR="$(echo "$MOUNT_OUT" | awk '/\/Volumes\// {sub(/^.*\/Volumes\//, "/Volumes/"); print; exit}')"

if [[ -z "$DEVICE" || -z "$MOUNT_DIR" ]]; then
    echo "Error: Failed to mount temporary DMG." >&2
    exit 1
fi

# Enable custom volume icon if SetFile is available
if command -v SetFile >/dev/null 2>&1 && [[ -f "$MOUNT_DIR/.VolumeIcon.icns" ]]; then
    SetFile -a C "$MOUNT_DIR" || true
fi

# Configure Finder window bounds, background image, and left/right icon positions
echo "==> Applying Finder icon-view layout (PrivacyGuard -> Applications)..."
if ! osascript <<EOF
tell application "Finder"
    tell disk "$VOL_NAME"
        open
        delay 1
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 140, 840, 568}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 104
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.png"
        delay 0.5
        set position of item "$APP_NAME.app" of container window to {175, 208}
        set position of item "Applications" of container window to {465, 208}
        close
        open
        update without registering applications
        delay 3
        close
    end tell
end tell
EOF
then
    echo "⚠️  Note: Finder AppleScript failed (check System Settings -> Privacy & Security -> Automation -> allow Terminal to control Finder). Without it, Finder falls back to alphabetical order (Applications on left, PrivacyGuard on right)." >&2
fi

# Wait for Finder to flush .DS_Store (icon coordinates) to the mounted volume before detaching
for _ in $(seq 1 15); do
    if [[ -s "$MOUNT_DIR/.DS_Store" ]]; then
        break
    fi
    sleep 1
done
if [[ -s "$MOUNT_DIR/.DS_Store" ]]; then
    echo "==> Verified .DS_Store written ($(wc -c < "$MOUNT_DIR/.DS_Store" | tr -d ' ') bytes)."
else
    echo "⚠️  Warning: .DS_Store was not flushed before detach; Finder may fall back to alphabetical order." >&2
fi
sleep 2
sync
echo "==> Detaching temporary DMG..."
hdiutil detach "$DEVICE"
DEVICE=""

echo "==> Compressing final DMG: $DMG_FINAL"
hdiutil convert "$DMG_TEMP" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -ov \
    -o "$DMG_FINAL"

echo "==> DMG ready: $DMG_FINAL"
ls -lh "$DMG_FINAL"
