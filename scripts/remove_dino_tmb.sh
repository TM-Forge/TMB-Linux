#!/usr/bin/env bash
# Remove Chromium's offline dinosaur game, its launch paths and game assets.
set -euo pipefail
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB REMOVE DINO' "$0" "$@"
fi
src="${1:?usage: remove_dino_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/tmb-remove-dino.cjs" "$src"
