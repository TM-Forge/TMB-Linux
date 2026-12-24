#!/usr/bin/env bash
# Keep text and icons readable across native and WebUI button states.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB BUTTON CONTRAST' "$0" "$@"
fi
src="${1:?usage: button_contrast_tmb.sh chromium-src}"
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
edit() {
  local file="$1"; shift
  sed "$@" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
palette="$src/chrome/browser/ui/color/chrome_color_mixers.cc"
# Toolbar ink drops are painted above their icons. Their alpha must stay low;
# solid orange would obscure the foreground even with a contrasting icon ID.
for id in ui::kColorSysStatePressed kColorToolbarInkDropRipple kColorTabStripControlButtonInkDropRipple; do
  edit "$palette" -e "s/tmb\\[$id\\] = {[^}]*};/tmb[$id] = {SkColorSetARGB(0x28, 0xFF, 0x78, 0x18)};/"
done
for id in kColorToolbarInkDropHover kColorTabStripControlButtonInkDrop; do
  edit "$palette" -e "s/tmb\\[$id\\] = {[^}]*};/tmb[$id] = {SkColorSetARGB(0x24, 0xFF, 0x78, 0x18)};/"
done
edit "$palette" -e 's/tmb\[kColorToolbarButtonIconHovered\] = {dark};/tmb[kColorToolbarButtonIconHovered] = {text};/' \
  -e 's/tmb\[ui::kColorSysOnPrimaryContainer\] = {text};/tmb[ui::kColorSysOnPrimaryContainer] = {dark};/'
if ! grep -Fq 'TMB menu buttons pair solid hover fills with selected foregrounds.' "$palette"; then
  edit "$palette" -e '/  tmb\[ui::kColorMenuItemForegroundSelected\] = {dark};/a\  // TMB menu buttons pair solid hover fills with selected foregrounds.\n  tmb[ui::kColorMenuButtonBackgroundSelected] = {orange};'
fi
if ! grep -Fq 'TMB native button surfaces keep orange and tonal labels readable.' "$palette"; then
  edit "$palette" -e '/  tmb\[ui::kColorMenuButtonBackgroundSelected\] = {orange};/a\  // TMB native button surfaces keep orange and tonal labels readable.\n  tmb[ui::kColorButtonBackground] = {SkColorSetRGB(0x20, 0x21, 0x26)};\n  tmb[ui::kColorButtonForeground] = {orange};\n  tmb[ui::kColorButtonBackgroundTonal] = {surface};\n  tmb[ui::kColorButtonBackgroundTonalFocused] = {surface};\n  tmb[ui::kColorButtonForegroundTonal] = {text};'
fi
# Orange tab backgrounds need their own dark text; toolbar hover stays light.
tabs="$src/chrome/browser/ui/tabs/tab_style.cc"
edit "$tabs" -e 's/hovered ? color_provider->GetColor(kColorToolbarButtonIconHovered)/hovered ? color_provider->GetColor(kColorTabForegroundActiveFrameActive)/'
# Tab foreground changes immediately; keep its background on the same state
# instead of briefly leaving dark text on the old dark background during fade.
tabs="$src/chrome/browser/ui/views/tabs/common/horizontal_tab_style_views.cc"
edit "$tabs" -e 's/selection_state, hovered, GetHoverAnimationValue(), frame_active,/selection_state, hovered \&\& IsHovering(),\n      hovered \&\& IsHovering() ? 1.0f : 0.0f, frame_active,/'

elements="$src/ui/webui/resources/cr_elements"
button="$elements/cr_button/cr_button.css"
# Replace the older hover block and keep one authoritative final rule.
sed '/^\/\* TMB readable text on orange button hover\. \*\//,$d; /^\/\* TMB button foregrounds and backgrounds change together\. \*\//,$d' "$button" > "$work/button.css"
cat "$root/assets/tmb/button_hover_contrast.css" >> "$work/button.css"
copy_changed "$work/button.css" "$button"
# Position the label above hover/ripple layers, including slotted text.
edit "$button" -e '/^#content {$/,/^}/c\#content {\n  display: inline;\n  position: relative;\n}'
row="$elements/cr_actionable_row_style_lit.css"
sed '/^\/\* TMB contrasting foregrounds on orange actionable rows\. \*\//,$d' "$row" > "$work/row.css"
cat "$root/assets/tmb/row_hover_contrast.css" >> "$work/row.css"
copy_changed "$work/row.css" "$row"
nav="$elements/cr_nav_menu_item_style_lit.css"
sed '/^\/\* TMB navigation hover uses a matched foreground and solid background\. \*\//,$d' "$nav" > "$work/nav.css"
cat "$root/assets/tmb/nav_hover_contrast.css" >> "$work/nav.css"
copy_changed "$work/nav.css" "$nav"
# Respect branded button colors when a caller supplies a custom background.
button="$src/ui/views/controls/button/md_text_button.cc"
edit "$button" -e 's/if (style_ == ui::ButtonStyle::kProminent \&\& GetState() != STATE_DISABLED) {/if (style_ == ui::ButtonStyle::kProminent \&\& GetState() != STATE_DISABLED \&\&\n      !bg_color_override_ \&\& !bg_color_id_override_) {/'
printf 'TMB contrasting button, menu, toolbar and navigation states applied.\n'
