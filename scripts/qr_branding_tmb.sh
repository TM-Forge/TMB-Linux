#!/usr/bin/env bash
# Use the TMB/TMOS product mark in Chromium's "Create QR code for this page".
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB QR BRANDING' "$0" "$@"
fi

src="${1:?usage: qr_branding_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/patch-tmb-source.cjs" qr "$src"
file="$src/components/qr_code_generator/bitmap_generator.cc"

