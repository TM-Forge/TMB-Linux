#!/usr/bin/env bash
# Keep TMB's internal URL completions to the six documented pages.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB INTERNAL PAGES OMNIBOX' "$0" "$@"
fi
src="${1:?usage: internal_pages_omnibox_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/patch-tmb-source.cjs" internal "$src"


printf 'TMB internal URL suggestions now show only the six documented pages.\n'
