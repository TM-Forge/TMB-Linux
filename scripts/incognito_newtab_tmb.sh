#!/usr/bin/env bash
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB INCOGNITO NEWTAB' "$0" "$@"
fi
src="${1:?usage: incognito_newtab_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/patch-tmb-source.cjs" incognito "$src"
file="$src/chrome/browser/ui/webui/new_tab_page_third_party/new_tab_page_third_party_ui.cc"
