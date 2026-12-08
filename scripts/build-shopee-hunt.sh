#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache"

swift build -c release --product ShopeeHunt --disable-sandbox --cache-path .build/cache --scratch-path .build -debug-info-format none

APP="build.noindex/Săn Shopee.app"
rm -rf "$APP" "build.noindex/ShopeeHunt.app"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
cp .build/release/ShopeeHunt "$APP/Contents/MacOS/ShopeeHunt"
cp Info-ShopeeHunt.plist "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ -d Resources ]; then
    cp Resources/ShopeeHuntIcon.icns "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null || true
    cp Resources/ShopeeHuntIcon-macOS.png "$APP/Contents/Resources/AppIcon.png" 2>/dev/null || cp Resources/AppIcon.png "$APP/Contents/Resources/AppIcon.png" 2>/dev/null || true
    if [ -d Resources/Licenses ]; then
        ditto Resources/Licenses "$APP/Contents/Resources/Licenses"
    fi
fi

for resource_bundle in .build/release/*.bundle(N); do
    ditto "$resource_bundle" "$APP/Contents/Resources/$(basename "$resource_bundle")"
done

SIGN_IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="-"
    SIGN_FLAGS=(--identifier "local.mactools.shopeehunt" -r='designated => identifier "local.mactools.shopeehunt"')
else
    echo "Signing Săn Shopee with identity: $SIGN_IDENTITY"
    SIGN_FLAGS=()
fi

codesign --force --deep --sign "$SIGN_IDENTITY" "${SIGN_FLAGS[@]}" "$APP"
echo "✅ Built $APP"
