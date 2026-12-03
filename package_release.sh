#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="GlanceTranslate"
VERSION="${1:-v1.0.0}"
APP_SOURCE="/Applications/$APP_NAME.app"
DIST_DIR="$ROOT_DIR/dist"
STAGING_DIR="$DIST_DIR/dmg-staging"
DMG_PATH="$DIST_DIR/${APP_NAME}-${VERSION}-macOS-arm64.dmg"
ZIP_PATH="$DIST_DIR/${APP_NAME}-${VERSION}-macOS-arm64.zip"

if [ ! -d "$APP_SOURCE" ]; then
    echo "App bundle not found at $APP_SOURCE; building first..."
    "$ROOT_DIR/build.sh"
fi

rm -rf "$DIST_DIR"
mkdir -p "$STAGING_DIR"

# Copy clean app bundle and add /Applications drag-install symlink
ditto "$APP_SOURCE" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

# Create compressed macOS DMG installer
hdiutil create \
    -volname "$APP_NAME $VERSION" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

# Create clean ZIP archive of the .app bundle
ditto -c -k --sequesterRsrc --keepParent "$APP_SOURCE" "$ZIP_PATH"

rm -rf "$STAGING_DIR"
echo "✅ Release packages ready:"
ls -lh "$DMG_PATH" "$ZIP_PATH"
