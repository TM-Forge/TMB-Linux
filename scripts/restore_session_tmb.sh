#!/usr/bin/env bash
# Restore the previous TMB browsing session after normal exits and crashes.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB RESTORE SESSION' "$0" "$@"
fi
src="${1:?usage: restore_session_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/patch-tmb-source.cjs" restore "$src"
file="$src/chrome/browser/prefs/session_startup_pref.cc"


printf 'TMB restores the previous browsing session by default.\n'
