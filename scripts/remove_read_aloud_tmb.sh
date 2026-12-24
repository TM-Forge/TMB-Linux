#!/usr/bin/env bash
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB REMOVE READ ALOUD' "$0" "$@"
fi
src="${1:?usage: remove_read_aloud_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/patch-tmb-source.cjs" readAloud "$src"


printf 'TMB removes Listen to this page from context menus and disables its command.\n'
