#!/usr/bin/env bash
set -euo pipefail

if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB DISABLE VERTICAL TABS' "$0" "$@"
fi
src="${1:?usage: disable_vertical_tabs_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/tmb-source-patches.cjs" disable-vertical-tabs "$src"
