#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="PrivacyGuard"
BIN_NAME="PrivacyGuard"
LABEL="org.privacyguard.app"
INSTALL_DIR="$HOME/Applications"
DEST_APP="$INSTALL_DIR/$APP_NAME.app"
BACKUP_APP="$INSTALL_DIR/$APP_NAME.app.bak"
PLIST_DEST="$HOME/Library/LaunchAgents/$LABEL.plist"

rollback() {
    echo "==> Upgrade failed, rolling back..." >&2
    if [[ -d "$BACKUP_APP" ]]; then
        rm -rf "$DEST_APP"
        mv "$BACKUP_APP" "$DEST_APP"
        launchctl bootstrap "gui/$(id -u)" "$PLIST_DEST" 2>/dev/null || true
    fi
    exit 1
}

"$ROOT_DIR/Scripts/build.sh"

echo "==> Stopping current instance..."
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true

rm -rf "$BACKUP_APP"
if [[ -d "$DEST_APP" ]]; then
    mv "$DEST_APP" "$BACKUP_APP"
fi

trap rollback ERR

cp -R "$ROOT_DIR/build/$APP_NAME.app" "$DEST_APP"
codesign --force --deep --sign - "$DEST_APP"
"$DEST_APP/Contents/MacOS/$BIN_NAME" --self-test

if [[ -f "$PLIST_DEST" ]]; then
    launchctl bootstrap "gui/$(id -u)" "$PLIST_DEST"
    launchctl kickstart -k "gui/$(id -u)/$LABEL"
else
    open "$DEST_APP"
fi

rm -rf "$BACKUP_APP"
echo "==> Upgrade completed successfully."
