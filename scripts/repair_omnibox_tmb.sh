#!/usr/bin/env bash
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB REPAIR OMNIBOX' "$0" "$@"
fi
src="$1"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
edit() {
  local file="$1"; shift
  sed "$@" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
frame="$src/chrome/browser/ui/views/omnibox/rounded_omnibox_results_frame.cc"
if ! grep -Fq '#include "ui/views/border.h"' "$frame"; then
  edit "$frame" -e '/#include "ui\/views\/bubble\/bubble_border.h"/i\#include "ui/views/border.h"'
fi
# GetShadowInsets was zero while BubbleBorder still reserved a 16px shadow.
# Clear the actual border too, so popup geometry agrees with its content.
edit "$frame" \
  -e '/^void RoundedOmniboxResultsFrame::SetElevation(int.*) {$/,/^}/c\void RoundedOmniboxResultsFrame::SetElevation(int) {\n  SetBorder(views::CreateEmptyBorder(gfx::Insets()));\n}'
# Remove the orphan line left by the earlier overlapping sed ranges.
awk '
  held!="" {
    if($0 !~ /^void RoundedOmniboxResultsFrame::SetElevation/)print held
    print; held=""; next
  }
  /^  const int corner_radius = 0;$/ {held=$0;next}
  {print}
  END {if(held!="")print held}
' "$frame" > "$work/edit"
copy_changed "$work/edit" "$frame"
edit "$frame" \
  -e '/  const int corner_radius = views::LayoutProvider::Get()->GetCornerRadiusMetric(/,+1c\  const int corner_radius = 0;' \
  -e 's/SetElevation(kDefaultElevation);/SetElevation(0);/'
edit "$src/chrome/browser/ui/views/omnibox/omnibox_row_view.cc" \
  -e 's/return gfx::Insets::TLBR(0, 0, 0, 16);/return gfx::Insets();/'
client="$src/chrome/browser/autocomplete/chrome_autocomplete_provider_client.cc"
edit "$client" \
  -e '/^ChromeAutocompleteProviderClient::GetBuiltinsToProvideAsUserTypes() {$/,/^}/c\ChromeAutocompleteProviderClient::GetBuiltinsToProvideAsUserTypes() {\n  return {};  // TMB never offers internal pages for partial ordinary input.\n}'
result="$src/components/omnibox/browser/autocomplete_result.cc"
node "$(dirname -- "${BASH_SOURCE[0]}")/patch-tmb-source.cjs" repairHistory "$src"
printf 'TMB omnibox popup border/row geometry repaired; internal-page suggestions removed.\n'
