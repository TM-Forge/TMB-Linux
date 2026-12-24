#!/usr/bin/env bash
set -euo pipefail
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB REMOVE PASSKEYS AND INTERNAL URLS' "$0" "$@"
fi
src="${1:?usage: remove_passkeys_and_internal_urls_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/tmb-source-patches.cjs" remove-passkeys "$src"
