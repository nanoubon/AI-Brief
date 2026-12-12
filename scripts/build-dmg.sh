#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

BUILD_FLAG=""
if [[ "${1:-}" == "--debug" ]]; then
    BUILD_FLAG="--debug"
fi

# 1. Build the .app bundle (release by default, or --debug)
"$ROOT_DIR/scripts/build-app.sh" ${BUILD_FLAG:+"$BUILD_FLAG"}

APP_DIR="$ROOT_DIR/build/AI Brief.app"
PLIST="$APP_DIR/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST" 2>/dev/null || echo "1.0.0")"
APP_NAME="AI Brief"
DMG_SLUG="AIBrief"
VOL_NAME="$APP_NAME $VERSION"

STAGING_DIR="$ROOT_DIR/build/dmg-staging"
RW_DMG="$ROOT_DIR/build/${DMG_SLUG}-${VERSION}-rw.dmg"
FINAL_DMG="$ROOT_DIR/build/${DMG_SLUG}-${VERSION}.dmg"

rm -rf "$STAGING_DIR" "$RW_DMG" "$FINAL_DMG"
mkdir -p "$STAGING_DIR"

echo "==> Staging $APP_NAME.app + Applications shortcut..."
ditto "$APP_DIR" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

ICON_SRC="$APP_DIR/Contents/Resources/AppIcon.icns"
if [[ -f "$ICON_SRC" ]]; then
    cp "$ICON_SRC" "$STAGING_DIR/.VolumeIcon.icns"
fi

echo "==> Creating temporary read-write disk image..."
hdiutil create \
    -volname "$VOL_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDRW \
    "$RW_DMG" >/dev/null

# Mark custom volume icon bit when Xcode SetFile is available
SETFILE_BIN="$(xcrun -f SetFile 2>/dev/null || true)"
if [[ -n "$SETFILE_BIN" && -f "$ICON_SRC" ]]; then
    MOUNT_DIR="$(mktemp -d /tmp/aibrief-dmg.XXXXXX)"
    hdiutil attach "$RW_DMG" -mountpoint "$MOUNT_DIR" -nobrowse -quiet
    "$SETFILE_BIN" -a C "$MOUNT_DIR" || true
    hdiutil detach "$MOUNT_DIR" -quiet
    rmdir "$MOUNT_DIR" 2>/dev/null || true
fi

echo "==> Compressing to final UDZO DMG..."
hdiutil convert "$RW_DMG" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -ov \
    -o "$FINAL_DMG" >/dev/null

rm -rf "$STAGING_DIR" "$RW_DMG"

echo "==> Verifying DMG checksum..."
hdiutil verify "$FINAL_DMG" >/dev/null

DMG_SIZE="$(du -h "$FINAL_DMG" | awk '{print $1}')"
echo "==> DMG ready: $FINAL_DMG ($DMG_SIZE)"
