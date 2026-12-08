#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache"

swift build -c release --product TransTools --disable-sandbox --cache-path .build/cache --scratch-path .build -debug-info-format none

APP="build.noindex/Trans Tools.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
cp .build/release/TransTools "$APP/Contents/MacOS/TransTools"
cp Info.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ -d Resources ]; then
    if [ -d Resources/SpeechRuntime ]; then
        ditto Resources/SpeechRuntime "$APP/Contents/Resources/SpeechRuntime"
    fi
    ditto Resources/SpeechNative "$APP/Contents/Resources/SpeechNative"
    codesign --force --sign - "$APP/Contents/Resources/SpeechNative/libsea_g2p_rs.dylib"
    ditto Resources/Licenses "$APP/Contents/Resources/Licenses"
    if [ -d Resources/Pronunciation ]; then
        mkdir -p "$APP/Contents/Resources/Pronunciation"
        cp -R Resources/Pronunciation/. "$APP/Contents/Resources/Pronunciation/"
    fi
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || true
    cp Resources/AppIcon.png "$APP/Contents/Resources/AppIcon.png" 2>/dev/null || true
    cp Resources/Mini.png "$APP/Contents/Resources/Mini.png" 2>/dev/null || true
    cp Resources/Mascot*.png "$APP/Contents/Resources/" 2>/dev/null || true
    if [ -d Resources/MascotActivities ]; then
        mkdir -p "$APP/Contents/Resources/MascotActivities"
        cp -R Resources/MascotActivities/. "$APP/Contents/Resources/MascotActivities/"
    fi
fi

for resource_bundle in .build/release/*.bundle(N); do
    ditto "$resource_bundle" "$APP/Contents/Resources/$(basename "$resource_bundle")"
done

SIGN_IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="-"
    SIGN_FLAGS=(--identifier "local.mactools.transtools" -r='designated => identifier "local.mactools.transtools"')
else
    echo "Signing Trans Tools with identity: $SIGN_IDENTITY"
    SIGN_FLAGS=()
fi

if [ -f "$APP/Contents/Resources/SpeechNative/libsea_g2p_rs.dylib" ]; then
    codesign --force --sign "$SIGN_IDENTITY" "$APP/Contents/Resources/SpeechNative/libsea_g2p_rs.dylib"
fi
codesign --force --deep --sign "$SIGN_IDENTITY" "${SIGN_FLAGS[@]}" "$APP"
echo "✅ Built $APP"
