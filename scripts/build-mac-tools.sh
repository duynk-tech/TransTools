#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache"

swift build -c release --product MacTools --disable-sandbox --cache-path .build/cache --scratch-path .build -debug-info-format none

APP="build.noindex/MacTools.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
cp .build/release/MacTools "$APP/Contents/MacOS/MacTools"
cp Info-MacTools.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ -d Resources ]; then
    # MacTools has its own icon so it doesn't look like a second Trans Tools in /Applications.
    # Regenerate with: swift scripts/prepare-mactools-icon.swift
    cp Resources/MacToolsIcon.icns "$APP/Contents/Resources/AppIcon.icns"
    cp Resources/MacToolsIcon.png "$APP/Contents/Resources/AppIcon.png"
    if [ -d Resources/Licenses ]; then
        ditto Resources/Licenses "$APP/Contents/Resources/Licenses"
    fi
fi

# Finder right-click menu (Finder Sync extension)
APPEX="$APP/Contents/PlugIns/MacToolsFinder.appex"
rm -rf "$APPEX"
mkdir -p "$APPEX/Contents/MacOS"
swiftc -O -parse-as-library -application-extension -module-name MacToolsFinder \
    -target "$(uname -m)-apple-macos14.0" -framework FinderSync \
    -Xlinker -e -Xlinker _NSExtensionMain \
    -module-cache-path .build/module-cache \
    Extensions/FinderSync/FinderSync.swift -o "$APPEX/Contents/MacOS/MacToolsFinder"
cp Extensions/FinderSync/Info.plist "$APPEX/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info-MacTools.plist)" "$APPEX/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Info-MacTools.plist)" "$APPEX/Contents/Info.plist"

for resource_bundle in .build/release/*.bundle(N); do
    ditto "$resource_bundle" "$APP/Contents/Resources/$(basename "$resource_bundle")"
done

SIGN_IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="-"
    SIGN_FLAGS=(--identifier "local.mactools.mactools" -r='designated => identifier "local.mactools.mactools"')
    EXT_SIGN_FLAGS=(--identifier "local.mactools.mactools.findersync")
else
    echo "Signing MacTools with identity: $SIGN_IDENTITY"
    SIGN_FLAGS=()
    EXT_SIGN_FLAGS=()
fi

codesign --force --deep --sign "$SIGN_IDENTITY" "${SIGN_FLAGS[@]}" "$APP"
codesign --force --sign "$SIGN_IDENTITY" "${EXT_SIGN_FLAGS[@]}" \
    --entitlements Extensions/FinderSync/FinderSync.entitlements \
    "$APPEX"
codesign --force --sign "$SIGN_IDENTITY" "${SIGN_FLAGS[@]}" "$APP"
echo "✅ Built $APP"
