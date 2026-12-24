#!/usr/bin/env bash
# Lock local transport security and keep New Tab offline.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB HISTORY POPUP' "$0" "$@"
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
commands="$src/ui/menus/tmb_commands.h"
actions="$src/chrome/browser/ui/tmb_removed_actions.h"
history="$src/chrome/browser/resources/history/app.ts"
sed_changed "$history" \
  "s/loadTimeData.getBoolean('isHistoryClustersEnabled')/false/" \
  "s/loadTimeData.getBoolean('isHistoryClustersVisible')/false/" \
  's/this.showHistoryClusters_ && !this.enableHistoryEmbeddings_/false/'
# Make the omnibox result surface rectangular and remove bottom/right dead space.
result="$src/chrome/browser/ui/views/omnibox/omnibox_result_view.cc"
sed_changed "$result" '/  const float half_row_height = OmniboxMatchCellView::kRowHeight \/ 2;/d' 's/gfx::RoundedCornersF radii = {0, half_row_height, half_row_height, 0};/gfx::RoundedCornersF radii(0);/'
popup="$src/chrome/browser/ui/views/omnibox/omnibox_popup_view_views.cc"
sed_changed "$popup" '/    int extra_bottom_padding =$/,+1c\    int extra_bottom_padding = 0;' '/    const size_t last_result_index = result_size - 1;/d'
frame="$src/chrome/browser/ui/views/omnibox/rounded_omnibox_results_frame.cc"
sed_changed "$frame" '/^gfx::Insets RoundedOmniboxResultsFrame::GetLocationBarAlignmentInsets() {$/,/^}/c\gfx::Insets RoundedOmniboxResultsFrame::GetLocationBarAlignmentInsets() {\n  return gfx::Insets();\n}' '/^gfx::Insets RoundedOmniboxResultsFrame::GetShadowInsets() {$/,/^}/c\gfx::Insets RoundedOmniboxResultsFrame::GetShadowInsets() {\n  return gfx::Insets();\n}'
printf 'TMB History popup behavior retained and popup edge padding cleared.\n'
