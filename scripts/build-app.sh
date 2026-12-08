#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"

zsh scripts/build-trans-tools.sh
zsh scripts/build-mac-tools.sh
zsh scripts/build-shopee-hunt.sh
