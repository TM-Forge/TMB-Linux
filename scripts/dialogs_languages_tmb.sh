#!/usr/bin/env bash
# Reproducible dialog, toggle and locked language fixes for TMB.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB DIALOGS LANGUAGES' "$0" "$@"
fi
src="$1"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
sed_changed() {
  local file="$1"; shift
  local expression
  local -a expressions=()
  for expression in "$@"; do expressions+=(-e "$expression"); done
  sed "${expressions[@]}" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
rewrite() {
  local file="$1" anchor="$2" marker="$3" body="$4"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v body="$body" '
    !done && !skip && index($0,anchor) {
      while((getline line<body)>0) print line;
      close(body); skip=1; next;
    }
    skip && $0=="}" {skip=0; done=1; next}
    skip {next}
    {print}
    END {if(!done || skip) exit 3}
  ' "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
# Remove the management shortcut from the existing delete-data dialog.
clear_html="$src/chrome/browser/resources/settings/clear_browsing_data_dialog/clear_browsing_data_dialog.html.ts"
sed_changed "$clear_html" '/    <cr-link-row id="manageOtherGoogleDataRow"/,/    <\/cr-link-row>/d'
clear_ts="$src/chrome/browser/resources/settings/clear_browsing_data_dialog/clear_browsing_data_dialog.ts"
sed_changed "$clear_ts" \
  '/^import type {CrLinkRowElement} /d' \
  '/^    manageOtherGoogleDataRow: CrLinkRowElement,$/d' \
  's/focusWithoutInk(this.\$.manageOtherGoogleDataRow)/focusWithoutInk(this.$.cancelButton)/'

# Keep keyboard focus visible with a thin inset outline, without a second box.
sed_changed "$src/ui/webui/resources/cr_elements/cr_button/cr_button.css" \
  's/outline: 2px solid var(--cr-focus-outline-color);/outline: 1px solid var(--cr-focus-outline-color);/' \
  's/outline-offset: 2px;/outline-offset: -1px;/'
md="$src/ui/views/controls/button/md_text_button.cc"
if ! grep -Fq 'TMB text-button focus is a single thin inset rectangle.' "$md"; then
  sed_changed "$md" '/  SetInstallFocusRingOnFocus(true);/a\  // TMB text-button focus is a single thin inset rectangle.\n  if (auto* ring = views::FocusRing::Get(this)) {\n    ring->SetHaloThickness(1.0f);\n    ring->SetHaloInset(0.0f);\n    ring->SetOutsetFocusRingDisabled(true);\n  }'
fi
if grep -Fq 'button_style == ui::ButtonStyle::kProminent);' "$md"; then
sed_changed "$md" \
  '/  SetProperty(kDrawFocusRingBackgroundOutline,/,+1c\  SetProperty(kDrawFocusRingBackgroundOutline, false);'
fi
cat > "$work/focus_radius" <<'CPP'
double GetCornerRadius(float) {
  // TMB focus indicators have square corners even with a rectangular path.
  return 0;
}
CPP
rewrite "$src/ui/views/controls/focus_ring.cc" 'double GetCornerRadius(float halo_thickness) {' 'TMB focus indicators have square corners even with a rectangular path.' "$work/focus_radius"

# Native switches paint their own circular thumb and pill track.
toggle="$src/ui/views/controls/button/toggle_button.cc"
sed_changed "$toggle" \
  's/const float corner_radius = sk_rect.height() \/ 2;/const float corner_radius = 0;/' \
  's/const SkScalar radius = track_rect.height() \/ 2;/const SkScalar radius = 0;/' \
  '/    canvas->DrawCircle(thumb_bounds.CenterPoint(), thumb_bounds.height() \/ 2.f,/,+1c\    // TMB native switch thumbs are square.\n    canvas->DrawRect(thumb_bounds, thumb_flags);'

# Remove the install-dialog Learn more button and its progress-step reference.
install="$src/chrome/browser/ui/views/web_apps/web_app_install_flow_dialog_delegate.cc"
sed_changed "$install" \
  '/      .AddExtraButton(/,/              .SetId(kLearnMoreButtonId))/d' \
  '/      dialog_model()->SetVisible(kLearnMoreButtonId, false);/d'

# Lock English (US) as the only preferred language.
prefs="$src/chrome/browser/prefs/chrome_command_line_pref_store.cc"
python3 - "$prefs" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = '''  // TMB preferred languages are fixed to Thai then English (US).
  SetValue("intl.selected_languages", base::Value("th,en-US"),
           WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  SetValue("intl.accept_languages", base::Value("th,en-US,en"),
           WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
'''
new = '''  // TMB preferred language is fixed to English (US).
  SetValue("intl.selected_languages", base::Value("en-US"),
           WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  SetValue("intl.accept_languages", base::Value("en-US,en"),
           WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
'''
if old in text:
    text = text.replace(old, new, 1)
elif new not in text:
    anchor = '  // TMB locked local privacy and removed-feature preferences.\n'
    if anchor not in text:
        raise SystemExit('TMB language preference anchor missing')
    text = text.replace(anchor, anchor + new, 1)
open(path, 'w').write(text)
PY
sed_changed "$src/chrome/browser/resources/settings/page_visibility.ts" 's/languages: true,/languages: false,/'
printf 'TMB dialogs updated: no data-management shortcut or install Learn more, thin square focus, rectangular switches, English-only preferred language without Settings controls.\n'
