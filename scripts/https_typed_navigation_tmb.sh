#!/usr/bin/env bash
# Make bare domain names entered in TMB's address/search bar use HTTPS first.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB HTTPS TYPED NAVIGATION' "$0" "$@"
fi

src="${1:?usage: https_typed_navigation_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/patch-tmb-source.cjs" https "$src"
file="$src/components/omnibox/common/omnibox_features.cc"


printf 'TMB schemeless address-bar navigation starts with HTTPS.\n'
