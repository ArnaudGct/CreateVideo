#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
    export SDKROOT="$DEVELOPER_DIR/SDKs/MacOSX26.5.sdk"
fi
mkdir -p .build/studio Livraison
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swift-module-cache"
swift build --scratch-path .build/studio --disable-sandbox -j 6
bin=$(swift build --scratch-path .build/studio --show-bin-path)
bundle="$PWD/Livraison/CreateVideo.app"
stage=$(mktemp -d "$PWD/.build/studio/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
contents="$stage/CreateVideo.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "$bin/App" "$contents/MacOS/CreateVideo"
cp -R "$bin/CreateVideo_App.bundle" "$contents/Resources/"
cp Resources/Outfit.ttf Resources/Outfit-OFL.txt AppIcon.icns "$contents/Resources/"
python3 Scripts/demo.py "$contents/Resources/Demonstration"
python3 - "$contents/Info.plist" <<'PY'
import plistlib,sys
with open(sys.argv[1],"wb") as target:
    plistlib.dump(dict(CFBundleName="CreateVideo",CFBundleDisplayName="CreateVideo",CFBundleExecutable="CreateVideo",
        CFBundleIdentifier="fr.arnaudgct.createvideo.development",CFBundleIconFile="AppIcon.icns",
        CFBundleVersion="133",CFBundleShortVersionString="1.3.0-dev.4",CFBundlePackageType="APPL",
        LSMinimumSystemVersion="13.0",NSHighResolutionCapable=True,CFBundleDevelopmentRegion="fr"),target)
PY
if [[ -n "${SDKROOT:-}" && "$SDKROOT" == */MacOSX26.5.sdk ]]; then
    "$DEVELOPER_DIR/usr/bin/vtool" -set-build-version macos 13.0 26.5 -replace -output "$stage/executable" "$contents/MacOS/CreateVideo"
    mv "$stage/executable" "$contents/MacOS/CreateVideo"
    chmod +x "$contents/MacOS/CreateVideo"
fi
codesign --force --deep --sign - "$stage/CreateVideo.app"
codesign --verify --deep --strict "$stage/CreateVideo.app"
if [[ -e "$bundle" ]]; then mv "$bundle" "$stage/previous.app"; fi
if ! mv "$stage/CreateVideo.app" "$bundle"; then
    if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$bundle"; fi
    exit 1
fi
echo "$bundle"
