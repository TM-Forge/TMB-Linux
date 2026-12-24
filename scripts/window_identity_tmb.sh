#!/usr/bin/env bash
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB WINDOW IDENTITY' "$0" "$@"
fi

src="${1:?usage: window_identity_tmb.sh chromium-src}"
file="$src/chrome/browser/ui/views/frame/browser_view.cc"
[[ -f "$file" ]] || { printf 'error: missing %s\n' "$file" >&2; exit 1; }
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

if ! grep -Fq 'TMB popup windows hide website identity in the title bar.' "$file"; then
  sed '/^std::u16string BrowserView::GetWindowTitle() const {$/a\  // TMB popup windows hide website identity in the title bar.\n  if (browser_->GetType() == BrowserWindowInterface::Type::TYPE_POPUP) {\n    return {};\n  }' "$file" > "$work/browser_view.cc"
  cp "$work/browser_view.cc" "$file"
fi

if ! grep -Fq 'TMB popup windows do not expose the website favicon as their window icon.' "$file"; then
  sed '/^ui::ImageModel BrowserView::GetWindowIcon() {$/a\  // TMB popup windows do not expose the website favicon as their window icon.\n  if (browser_->GetType() == BrowserWindowInterface::Type::TYPE_POPUP) {\n    return ui::ImageModel();\n  }' "$file" > "$work/browser_view.cc"
  cp "$work/browser_view.cc" "$file"
fi

printf 'TMB popup windows now use no page title or favicon in the window frame.\n'
