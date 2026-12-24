#!/usr/bin/env bash
# Match the tab strip, address toolbar and address field to one dark surface.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB TOOLBAR COLORS' "$0" "$@"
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
mixers="$src/chrome/browser/ui/color/chrome_color_mixers.cc"
# Keep the original TMB row colors: dark tab strip, gray toolbar, darker search field.
sed_changed "$mixers" \
  's/constexpr SkColor surface = SkColorSetRGB([^)]*);/constexpr SkColor surface = SkColorSetRGB(0x30, 0x32, 0x38);/'
for id in ui::kColorFrameActive ui::kColorFrameInactive \
    kColorTabBackgroundInactiveFrameActive kColorTabBackgroundInactiveFrameInactive \
    kColorNewTabButtonBackgroundFrameActive kColorNewTabButtonBackgroundFrameInactive \
    kColorNewTabButtonCRBackgroundFrameActive kColorNewTabButtonCRBackgroundFrameInactive; do
  sed_changed "$mixers" "s/tmb\\[$id\\] = {[^}]*};/tmb[$id] = {SkColorSetRGB(0x16, 0x17, 0x1B)};/"
done
for id in kColorTabBackgroundActiveFrameActive kColorTabBackgroundActiveFrameInactive \
    kColorTabBackgroundSelectedFrameActive kColorTabBackgroundSelectedFrameInactive; do
  sed_changed "$mixers" "s/tmb\\[$id\\] = {[^}]*};/tmb[$id] = {selected};/"
done
sed_changed "$mixers" 's/tmb\[kColorToolbar\] = {[^}]*};/tmb[kColorToolbar] = {surface};/'
for id in kColorLocationBarBackground kColorLocationBarBackgroundHovered; do
  sed_changed "$mixers" "s/tmb\\[$id\\] = {[^}]*};/tmb[$id] = {SkColorSetRGB(0x20, 0x21, 0x26)};/"
done
# Keep the focused field the same distinct color as its idle state.
if ! grep -Fq 'TMB focused address field retains its own dark surface.' "$mixers"; then
  sed_changed "$mixers" '/  tmb\[kColorLocationBarBackgroundHovered\] =/a\  // TMB focused address field retains its own dark surface.\n  tmb[kColorOmniboxResultsBackground] = {SkColorSetRGB(0x20, 0x21, 0x26)};'
fi
sed_changed "$mixers" 's/tmb\[kColorTabForegroundActiveFrameActive\] = {text};/tmb[kColorTabForegroundActiveFrameActive] = {dark};/' \
  's/tmb\[kColorTabForegroundActiveFrameInactive\] = {text};/tmb[kColorTabForegroundActiveFrameInactive] = {dark};/'
printf 'TMB row colors: tab strip #16171b, address toolbar #303238, address field #202126; orange active tabs retained.\n'
