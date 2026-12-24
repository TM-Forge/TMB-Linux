#!/usr/bin/env bash
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB REMOVE TOOLBAR SEPARATOR' "$0" "$@"
fi

src="${1:?usage: remove_toolbar_separator_tmb.sh chromium-src}"
file="$src/chrome/browser/ui/views/frame/contents_separator.cc"
[[ -f "$file" ]] || { printf 'error: missing %s\n' "$file" >&2; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if ! grep -Fq 'TMB removes the toolbar separator and its layout space.' "$file"; then
  sed '/^  \/\/ BrowserViewLayout will respect either the height or width of this,$/,+3c\  // TMB removes the toolbar separator and its layout space.\n  SetPreferredSize(gfx::Size());' "$file" > "$work/contents_separator.cc"
  cp "$work/contents_separator.cc" "$file"
fi

printf 'TMB toolbar separator removed; web content now begins directly below the toolbar.\n'
