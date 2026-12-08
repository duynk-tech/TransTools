#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"

# Clean up any legacy or duplicate app bundle names in /Applications and ~/Applications
LEGACY_NAMES=(
    "TransTools.app"
    "Trans Tools.app"
    "MacTool.app"
    "MacTools.app"
    "ShopeeHunt.app"
    "Săn Shopee.app"
)

for name in "${LEGACY_NAMES[@]}"; do
    rm -rf "/Applications/$name" "$HOME/Applications/$name" 2>/dev/null || true
done

for app in "Trans Tools.app" "MacTools.app" "Săn Shopee.app"; do
    if [ -d "build.noindex/$app" ]; then
        ditto "build.noindex/$app" "/Applications/$app"
        echo "✅ Installed /Applications/$app"
    fi
done

# Spotlight/Launchpad list every bundle LaunchServices has ever seen with the same
# bundle id (build.noindex/ copies, updater temp dirs, Trash), which shows up as duplicates.
# Keep only the copies in /Applications registered.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -dump 2>/dev/null \
    | sed -n 's/^path: *\(.*\.app\) (0x[0-9a-f]*)$/\1/p' \
    | grep -E '/(Trans ?Tools|MacTools?|ShopeeHunt|Săn Shopee)[^/]*\.app$' \
    | grep -v -E '^/Applications/(Trans Tools|MacTools|Săn Shopee)\.app$' \
    | sort -u \
    | while IFS= read -r stale; do
        "$LSREGISTER" -u "$stale" 2>/dev/null || true
    done
for app in "Trans Tools.app" "MacTools.app" "Săn Shopee.app"; do
    [ -d "/Applications/$app" ] && "$LSREGISTER" -f "/Applications/$app" 2>/dev/null || true
done
echo "✅ Cleaned duplicate LaunchServices registrations"
