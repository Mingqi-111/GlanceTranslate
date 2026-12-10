#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="GlanceTranslate"
APP_BUNDLE="/Applications/$APP_NAME.app"
SRC_DIR="$ROOT_DIR/Sources"
# Version can be overridden (e.g. by CI from a git tag): APP_VERSION=1.2.0 ./build.sh
APP_VERSION="${APP_VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
# Headless TranslationSession(installedSource:target:) requires macOS 26.
MIN_MACOS="26.0"

# Remove any stale workspace copy so macOS TCC only sees a single bundle path
rm -rf "$ROOT_DIR/$APP_NAME.app"
pkill -x "$APP_NAME" 2>/dev/null || true
sleep 0.2

echo "Building $APP_NAME into $APP_BUNDLE..."
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cat > "$APP_BUNDLE/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDisplayName</key>
    <string>GlanceTranslate</string>
    <key>CFBundleExecutable</key>
    <string>GlanceTranslate</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.glancetranslate</string>
    <key>CFBundleName</key>
    <string>GlanceTranslate</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$APP_VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_MACOS}</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

swiftc \
    -target "$(uname -m)-apple-macos${MIN_MACOS}" \
    -parse-as-library \
    -O \
    -framework AppKit \
    -framework SwiftUI \
    -framework Combine \
    -framework Carbon \
    -framework NaturalLanguage \
    -framework Network \
    -framework Translation \
    -framework ApplicationServices \
    "$SRC_DIR/DebugLog.swift" \
    "$SRC_DIR/SecretsStore.swift" \
    "$SRC_DIR/Models.swift" \
    "$SRC_DIR/CSTerminologyDictionary.swift" \
    "$SRC_DIR/LanguageFilter.swift" \
    "$SRC_DIR/SelectionExtractor.swift" \
    "$SRC_DIR/GlobalInteractionMonitor.swift" \
    "$SRC_DIR/TranslationEngines.swift" \
    "$SRC_DIR/HUDPanelController.swift" \
    "$SRC_DIR/SettingsView.swift" \
    "$SRC_DIR/AppDelegate.swift" \
    -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

codesign --force --deep --sign - "$APP_BUNDLE"
touch "$APP_BUNDLE"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_BUNDLE" >/dev/null 2>&1 || true
echo "✅ Built and signed: $APP_BUNDLE"
