#!/usr/bin/env bash
# Use dark audio-playing icons on active or hovered TMB tabs.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB TAB AUDIO HOVER CONTRAST' "$0" "$@"
fi

src="${1:?usage: tab_audio_hover_contrast_tmb.sh chromium-src}"
node "$(dirname -- "${BASH_SOURCE[0]}")/patch-tmb-source.cjs" tabAudio "$src"
file="$src/chrome/browser/ui/views/tabs/tab/alert_indicator_button.cc"
[[ -f "$file" ]] || { printf 'error: missing %s\n' "$file" >&2; exit 1; }

