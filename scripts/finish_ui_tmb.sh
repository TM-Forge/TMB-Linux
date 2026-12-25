#!/usr/bin/env bash
# Reproducible fixes from the seven UI screenshots of 2026-10-14.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB FINISH UI' "$0" "$@"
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
# Remove the systems from the original Languages page, including search views.
index="$src/chrome/browser/resources/settings/languages_page/languages_page_index.html.ts"
python3 - "$index" <<'PY_LANGS_INDEX'
import re, sys
from pathlib import Path
path = Path(sys.argv[1])
text = path.read_text()
text = re.sub(
    r'\n  <settings-spell-check-page[^>]*>\n  </settings-spell-check-page>\n',
    '\n', text)
text = re.sub(
    r'\n  <settings-translate-page[^>]*>.*?</settings-translate-page>\n',
    '\n', text, flags=re.S)
text = re.sub(
    r'\n<if expr="not is_macosx">\n.*?\n</if>\n',
    '\n', text, flags=re.S)
path.write_text(text)
PY_LANGS_INDEX
index_ts="$src/chrome/browser/resources/settings/languages_page/languages_page_index.ts"
sed_changed "$index_ts" \
  "/^import '.\/spell_check_page.js';/d; /^import '.\/translate_page.js';/d; /^import '.\/edit_dictionary_page.js';/d" \
  "s/\['languages', 'spellCheck', 'translate'\]/['languages']/" \
  '/        case routes.EDIT_DICTIONARY:/,/          break;/d'
router="$src/chrome/browser/resources/settings/router.ts"
if ! grep -Fq 'TMB rejects removed language-tool routes.' "$router"; then
  sed_changed "$router" '/  getRouteForPath(path: string): Route|null {/a\    // TMB rejects removed language-tool routes.\n    if (/^\\/(spellCheck|editDictionary|translate)(\\/|$)/.test(path)) {\n      return null;\n    }'
fi
prefs="$src/chrome/browser/prefs/chrome_command_line_pref_store.cc"
if ! grep -Fq '"browser.enable_spellchecking"' "$prefs"; then
sed_changed "$prefs" 's/"search.suggest_enabled", "spellcheck.use_spelling_service",/"search.suggest_enabled", "spellcheck.use_spelling_service",\n      "browser.enable_spellchecking",/'
fi
cat > "$work/load" <<'CPP'
void SpellcheckService::LoadDictionaries() {
  // TMB never loads or downloads spell-check dictionaries.
  hunspell_dictionaries_.clear();
  dictionaries_loaded_ = true;
}
CPP
rewrite "$src/chrome/browser/spellchecker/spellcheck_service.cc" 'void SpellcheckService::LoadDictionaries() {' 'TMB never loads or downloads spell-check dictionaries.' "$work/load"
cat > "$work/enabled" <<'CPP'
bool SpellcheckService::IsSpellcheckEnabled() const {
  // TMB disables spell checking for every existing and new profile.
  return false;
}
CPP
rewrite "$src/chrome/browser/spellchecker/spellcheck_service.cc" 'bool SpellcheckService::IsSpellcheckEnabled() const {' 'TMB disables spell checking for every existing and new profile.' "$work/enabled"
cat > "$work/download" <<'CPP'
void SpellcheckHunspellDictionary::DownloadDictionary(GURL) {
  // TMB has no dictionary downloader, including retry paths.
}
CPP
rewrite "$src/chrome/browser/spellchecker/spellcheck_hunspell_dictionary.cc" 'void SpellcheckHunspellDictionary::DownloadDictionary(GURL url) {' 'TMB has no dictionary downloader, including retry paths.' "$work/download"
# The menu owns its SVG, so it does not depend on a missing iconset registration.
menu="$src/chrome/browser/resources/settings/settings_menu/settings_menu.html.ts"
sed_changed "$menu" \
  's/#about-menu > cr-icon /#about-menu > svg /' \
  '/          <cr-icon icon="settings:chrome-product"><\/cr-icon>/c\          <svg width="20" height="20" viewBox="0 0 375 375"\n              aria-hidden="true" focusable="false">\n            <g fill="currentColor">\n              <path d="M43 43h289v45H209v244h-42V88H43z"></path>\n              <path d="M43 131h289v45H85v36h124v45H85v35h247v45H43z"></path>\n            </g>\n          </svg>'
# Zero corner radius previously turned separator overlap negative, adding gaps.
cat > "$work/overlap" <<'CPP'
int TabStyle::GetTabOverlap() const {
  // TMB rectangular tabs meet edge to edge, without negative overlap gaps.
  return 0;
}
CPP
rewrite "$src/chrome/browser/ui/tabs/tab_style.cc" 'int TabStyle::GetTabOverlap() const {' 'TMB rectangular tabs meet edge to edge' "$work/overlap"
# Find remains available via Ctrl+F and its own bar, never as an omnibox action.
model="$src/chrome/browser/ui/page_action/page_action_model.cc"
if ! grep -Fq 'TMB Find uses its own bar and never appears in the address field.' "$model"; then
  sed_changed "$model" '/bool PageActionModel::GetVisible() const {/a\  // TMB Find uses its own bar and never appears in the address field.\n  if (action_id_ == kActionFind) return false;'
fi
cat > "$work/icon_radius" <<'CPP'
gfx::RoundedCornersF IconLabelBubbleView::GetCornerRadii() const {
  // TMB site and page-action hover backgrounds always have square corners.
  return gfx::RoundedCornersF();
}
CPP
rewrite "$src/chrome/browser/ui/views/location_bar/icon_label_bubble_view.cc" 'gfx::RoundedCornersF IconLabelBubbleView::GetCornerRadii() const {' 'TMB site and page-action hover backgrounds always have square corners.' "$work/icon_radius"
# Own the one-pixel address border; the stock FocusRing rounds rectangular paths.
location="$src/chrome/browser/ui/views/location_bar/location_bar_view.cc"
sed_changed "$location" \
  '/          return v->GetOmniboxController()->edit_model()->is_caret_visible() &&/,+1c\          // TMB paints a thin rectangular focus border in RefreshBackground.\n          return false;' \
  's/views::InstallPillHighlightPathGenerator(this);/views::InstallRectHighlightPathGenerator(this);/'
cat > "$work/location_radius" <<'CPP'
int LocationBarView::ComputeBorderRadius(gfx::Size) {
  // TMB address fields have square corners in idle and focused states.
  return 0;
}
CPP
rewrite "$location" 'int LocationBarView::ComputeBorderRadius(gfx::Size size) {' 'TMB address fields have square corners in idle and focused states.' "$work/location_radius"
if ! grep -Fq 'TMB one-pixel address border stays inside the original field bounds.' "$location"; then
  awk '
    /void LocationBarView::RefreshBackground\(\)/ {inside=1}
    inside && /^  if \(is_popup_mode_\) \{/ {
      print "  // TMB one-pixel address border stays inside the original field bounds.";
      print "  border_color = color_provider->GetColor(";
      print "      is_caret_visible ? static_cast<ui::ColorId>(ui::kColorFocusableBorderFocused)";
      print "                       : kColorLocationBarBorderOpaque);";
      done=1; inside=0;
    }
    {print}
    END {if(!done) exit 3}
  ' "$location" > "$work/edit"
  copy_changed "$work/edit" "$location"
fi
sed_changed "$location" 's/is_caret_visible ? ui::kColorFocusableBorderFocused/is_caret_visible ? static_cast<ui::ColorId>(ui::kColorFocusableBorderFocused)/'
mixers="$src/chrome/browser/ui/color/chrome_color_mixers.cc"
sed_changed "$mixers" \
  's/tmb\[kColorLocationBarBorder\] = {SK_ColorTRANSPARENT};/tmb[kColorLocationBarBorder] = {SkColorSetRGB(0x58, 0x59, 0x60)};/' \
  's/tmb\[kColorLocationBarBorderOpaque\] = {surface};/tmb[kColorLocationBarBorderOpaque] = {SkColorSetRGB(0x58, 0x59, 0x60)};/'
# No residual translation-target annotations in the retained language ordering UI.
languages="$src/chrome/browser/resources/settings/languages_page/languages_page.html.ts"
if grep -Fq 'this.isTranslationTarget_' "$languages"; then
  sed_changed "$languages" '/      <div class="list-item /,+1c\      <div class="list-item ${this.getLanguageItemClass_(item.language.code)}"'
fi
sed_changed "$languages" '/          <div class="target-info secondary">/,/          <\/div>/d'
printf 'TMB screenshot fixes applied: language tools removed, embedded About icon, adjoining tabs, thin square address border, Find outside omnibox.\n'
