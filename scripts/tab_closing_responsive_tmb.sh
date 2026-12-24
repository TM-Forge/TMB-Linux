#!/usr/bin/env bash
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB TAB CLOSING RESPONSIVE' "$0" "$@"
fi
src="${1:?usage: tab_closing_responsive_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/patch-tmb-source.cjs" tabClosing "$src"


printf 'TMB tabs re-expand 500 ms after mouse tab-closing stops.\n'
