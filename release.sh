#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
version=${1:-}
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "Usage : ./release.sh 1.3.0" >&2
    exit 2
fi
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
    export SDKROOT="$DEVELOPER_DIR/SDKs/MacOSX26.5.sdk"
fi
mkdir -p .build/production
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swift-module-cache"
swift build -c release --scratch-path .build/production --disable-sandbox -j 6
bin=$(swift build -c release --scratch-path .build/production --show-bin-path)
stage=$(mktemp -d "$PWD/.build/production/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
contents="$stage/image/CreateVideo.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
cp "$bin/App" "$contents/MacOS/CreateVideo"
cp -R "$bin/CreateVideo_App.bundle" "$contents/Resources/"
cp AppIcon.icns Resources/Outfit.ttf Resources/Outfit-OFL.txt "$contents/Resources/"
python3 - "$contents/Info.plist" "$version" <<'PY'
import plistlib,sys
with open(sys.argv[1],"wb") as target:
    plistlib.dump(dict(CFBundleName="CreateVideo",CFBundleDisplayName="CreateVideo",CFBundleExecutable="CreateVideo",
        CFBundleIdentifier="com.projectbuilder.app",CFBundleIconFile="AppIcon.icns",CFBundleVersion=sys.argv[2],
        CFBundleShortVersionString=sys.argv[2],CFBundlePackageType="APPL",LSMinimumSystemVersion="13.0",
        NSHighResolutionCapable=True,CFBundleDevelopmentRegion="fr"),target)
PY
if [[ "${SDKROOT:-}" == */MacOSX26.5.sdk ]]; then
    "$DEVELOPER_DIR/usr/bin/vtool" -set-build-version macos 13.0 26.5 -replace -output "$stage/executable" "$contents/MacOS/CreateVideo"
    mv "$stage/executable" "$contents/MacOS/CreateVideo"
    chmod +x "$contents/MacOS/CreateVideo"
fi
codesign --force --deep --sign "${DEVELOPER_ID_APPLICATION:--}" "$stage/image/CreateVideo.app"
codesign --verify --deep --strict "$stage/image/CreateVideo.app"
ln -s /Applications "$stage/image/Applications"
hdiutil create -quiet -volname "CreateVideo $version" -srcfolder "$stage/image" -format UDZO "$stage/CreateVideo.dmg"
hdiutil verify -quiet "$stage/CreateVideo.dmg"
mv "$stage/CreateVideo.dmg" "CreateVideo-v$version.dmg"
echo "$PWD/CreateVideo-v$version.dmg"
