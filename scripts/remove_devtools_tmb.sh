#!/usr/bin/env bash
# Remove the DevTools entry points TMB still exposed: keyboard accelerators,
# IDC_DEV_TOOLS* commands, and the page context-menu Inspect item.
set -euo pipefail
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB REMOVE DEVTOOLS' "$0" "$@"
fi
src="${1:?usage: remove_devtools_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/tmb-remove-devtools.cjs" "$src"
