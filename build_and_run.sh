#!/bin/bash
set -e

APP_NAME="CreateVideo"
BUILD_DIR=".build/debug"
APP_BUNDLE="${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MAC_OS="${CONTENTS}/MacOS"
RESOURCES="${CONTENTS}/Resources"

# Les Command Line Tools de macOS 27.0 livrent actuellement un SDK SwiftUI
# incompatible avec leur propre compilateur. Le SDK 26.5 installé à côté est
# compatible et produit une application qui fonctionne normalement sous 27.
COMPATIBLE_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
if [ -d "${COMPATIBLE_SDK}" ]; then
    export SDKROOT="${COMPATIBLE_SDK}"
    echo "🧰 SDK de compilation : macOS 26.5 (compatible macOS 27)"
fi

# Garder les caches du compilateur dans le projet évite les anciens caches
# créés par une autre version des Command Line Tools.
export CLANG_MODULE_CACHE_PATH="$(pwd)/.build/clang-module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$(pwd)/.build/swift-module-cache"
mkdir -p "${CLANG_MODULE_CACHE_PATH}" "${SWIFTPM_MODULECACHE_OVERRIDE}"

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

# SwiftPM en ligne de commande inscrit à tort le minimum de déploiement (13.0)
# comme version de SDK. macOS s'en sert pour choisir l'apparence des contrôles
# SwiftUI : corriger cette valeur conserve le rendu moderne de macOS 27.
if command -v vtool >/dev/null 2>&1; then
    PATCHED_EXECUTABLE="${MAC_OS}/${APP_NAME}.patched"
    xcrun vtool \
        -set-build-version macos 13.0 26.5 \
        -replace \
        -output "${PATCHED_EXECUTABLE}" \
        "${MAC_OS}/${APP_NAME}"
    mv "${PATCHED_EXECUTABLE}" "${MAC_OS}/${APP_NAME}"
    chmod +x "${MAC_OS}/${APP_NAME}"
    echo "🎨 Apparence native moderne activée"
fi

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
    <string>1.2.1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST_EOF

xattr -cr "${APP_BUNDLE}" 2>/dev/null || true
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "🚀 Lancement de l'application..."
open "${APP_BUNDLE}"
