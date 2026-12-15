#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="PrivacyGuard"
BIN_NAME="PrivacyGuard"
LABEL="org.privacyguard.app"
INSTALL_DIR="$HOME/Applications"
DEST_APP="$INSTALL_DIR/$APP_NAME.app"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_DEST="$LAUNCH_AGENTS_DIR/$LABEL.plist"
LOG_DIR="$HOME/Library/Logs/$APP_NAME"

"$ROOT_DIR/Scripts/build.sh"

mkdir -p "$INSTALL_DIR" "$LAUNCH_AGENTS_DIR" "$LOG_DIR"

echo "==> Stopping existing agent (if running)..."
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true

echo "==> Installing to $DEST_APP..."
rm -rf "$DEST_APP"
cp -R "$ROOT_DIR/build/$APP_NAME.app" "$DEST_APP"
codesign --force --deep --sign - "$DEST_APP"

echo "==> Installing LaunchAgent plist..."
sed \
    -e "s|__APP_BINARY_PATH__|$DEST_APP/Contents/MacOS/$BIN_NAME|g" \
    -e "s|__LOG_DIR__|$LOG_DIR|g" \
    "$ROOT_DIR/Launchd/local.privacy-guard.plist.template" > "$PLIST_DEST"

echo "==> Starting LaunchAgent..."
launchctl bootstrap "gui/$(id -u)" "$PLIST_DEST"
launchctl kickstart -k "gui/$(id -u)/$LABEL"

echo "==> Installed and started $APP_NAME."
