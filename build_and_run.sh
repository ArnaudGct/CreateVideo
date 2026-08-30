#!/bin/bash
set -e

APP_NAME="CreateVideo"
BUILD_DIR=".build/debug"
APP_BUNDLE="${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MAC_OS="${CONTENTS}/MacOS"
RESOURCES="${CONTENTS}/Resources"

echo "⏳ Fermeture des instances existantes..."
killall CreateVideo 2>/dev/null || true
sleep 0.5

echo "⏳ Compilation du projet avec Swift Package Manager..."
swift build

echo "📦 Création du bundle macOS (.app)..."
mkdir -p "$MAC_OS"
mkdir -p "$RESOURCES"

rm -f "$MAC_OS/${APP_NAME}"
cp "${BUILD_DIR}/App" "$MAC_OS/${APP_NAME}"
chmod +x "$MAC_OS/${APP_NAME}"
if [ -d "${BUILD_DIR}/CreateVideo_App.bundle" ]; then
    cp -R "${BUILD_DIR}/CreateVideo_App.bundle" "$RESOURCES/"
fi

if [ -f "AppIcon.icns" ]; then
    cp "AppIcon.icns" "$RESOURCES/AppIcon.icns"
fi

cat > "$CONTENTS/Info.plist" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIconFile</key>
    <string>AppIcon.icns</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>com.projectbuilder.app</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST_EOF

xattr -cr "${APP_BUNDLE}" 2>/dev/null || true

echo "🚀 Lancement de l'application..."
open "${APP_BUNDLE}"
