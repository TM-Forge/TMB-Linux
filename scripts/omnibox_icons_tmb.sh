#!/usr/bin/env bash
# Remove the search/Bing glyph from the TMB search field and search suggestion rows.
set -euo pipefail

if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
  source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
  tma_ui_optional 'TMB OMNIBOX ICONS' "$0" "$@"
fi

src="${1:?usage: omnibox_icons_tmb.sh chromium-src}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
include() {
  local file="$1" header="$2"
  grep -Fq "#include \"$header\"" "$file" && return 0
  sed "0,/#include /s@#include @#include \"$header\"\n#include @" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}

view="$src/chrome/browser/ui/omnibox/omnibox_view.cc"
edit_model="$src/chrome/browser/ui/omnibox/omnibox_edit_model.cc"
match_cell="$src/chrome/browser/ui/views/omnibox/omnibox_match_cell_view.cc"
location="$src/chrome/browser/ui/views/location_bar/location_bar_view.cc"
for file in "$view" "$edit_model" "$match_cell" "$location"; do
  [[ -f "$file" ]] || {
    printf 'error: omnibox source missing: %s\n' "$file" >&2
    exit 1
  }
done

# Search field: no search-provider favicon and no generic search glyph.
if ! grep -Fq 'TMB hides search and default-provider icons in the search field.' "$view"; then
  awk '
    /AutocompleteMatch match = controller\(\)->edit_model\(\)->CurrentMatch\(\);/ {
      print
      print "  if (controller()->edit_model()->GetText().empty() ||"
      print "      AutocompleteMatch::IsSearchType(match.type)) {"
      print "    // TMB hides search and default-provider icons in the search field."
      print "    return ui::ImageModel();"
      print "  }"
      done = 1
      next
    }
    { print }
    END { if (!done) exit 3 }
  ' "$view" > "$work/edit"
  copy_changed "$work/edit" "$view"
fi

if ! grep -Fq 'TMB hides search and provider icons from search suggestion rows.' "$edit_model"; then
  awk '
    /gfx::Image OmniboxEditModel::GetMatchIcon\(/ { in_match_icon = 1 }
    in_match_icon && /^  if \(!match\.icon_url\.is_empty\(\)\) \{$/ {
      print "  if (AutocompleteMatch::IsSearchType(match.type)) {"
      print "    // TMB hides search and provider icons from search suggestion rows."
      print "    return gfx::Image();"
      print "  }"
      print ""
      in_match_icon = 0
      done = 1
    }
    { print }
    END { if (!done) exit 3 }
  ' "$edit_model" > "$work/edit"
  copy_changed "$work/edit" "$edit_model"
fi

# Suggestion rows: hide the icon column for search suggestions and compact the text.
if ! grep -Fq 'TMB search suggestions have no leading search icon.' "$match_cell"; then
  awk '
    /  \/\/ Set up the small icon\./ { setup_icon = 1 }
    setup_icon && /: icon_view_->GetPreferredSize\(\)\);/ {
      print
      print "  // TMB search suggestions have no leading search icon."
      print "  icon_view_->SetVisible(layout_style_ != LayoutStyle::SEARCH_SUGGESTION);"
      setup_icon = 0
      done = 1
      next
    }
    { print }
    END { if (!done) exit 3 }
  ' "$match_cell" > "$work/edit"
  copy_changed "$work/edit" "$match_cell"
fi
if ! grep -Fq 'TMB search suggestion rows align text without an icon column.' "$match_cell"; then
  awk '
    /int OmniboxMatchCellView::GetTextIndent\(\) const \{/ {
      print
      print "  // TMB search suggestion rows align text without an icon column."
      print "  if (layout_style_ == LayoutStyle::SEARCH_SUGGESTION) {"
      print "    return 12;"
      print "  }"
      done = 1
      next
    }
    { print }
    END { if (!done) exit 3 }
  ' "$match_cell" > "$work/edit"
  copy_changed "$work/edit" "$match_cell"
fi

# Location bar: hide the leading icon when the field is searching or empty.
include "$location" 'components/omnibox/browser/autocomplete_match.h'
if ! grep -Fq 'TMB hides the search/Bing icon from the search field.' "$location"; then
  awk '
    /int LocationBarView::GetMinimumLeadingWidth\(\) const \{/ {
      print
      print "  if (GetOmniboxController() &&"
      print "      !GetOmniboxController()->edit_model()->ShouldShowCurrentPageIcon() &&"
      print "      (GetOmniboxController()->edit_model()->GetText().empty() ||"
      print "       AutocompleteMatch::IsSearchType("
      print "           GetOmniboxController()->edit_model()->CurrentMatch().type))) {"
      print "    // TMB hides the search/Bing icon from the search field."
      print "    return 0;"
      print "  }"
      done_min_width = 1
      next
    }
    /  \/\/ TMB keeps the search icon visible while editing\./ {
      if ((getline next_line) <= 0 ||
          next_line != "  if (ShouldShowKeywordBubble()) {") {
        exit 3
      }
      print "  // TMB hides the search/Bing icon from the search field."
      print "  const bool tmb_hide_search_box_icon ="
      print "      GetOmniboxController() &&"
      print "      !GetOmniboxController()->edit_model()->ShouldShowCurrentPageIcon() &&"
      print "      (GetOmniboxController()->edit_model()->GetText().empty() ||"
      print "       AutocompleteMatch::IsSearchType("
      print "           GetOmniboxController()->edit_model()->CurrentMatch().type));"
      print "  if (tmb_hide_search_box_icon) {"
      print "    location_icon_view_->SetVisible(false);"
      print "  } else if (ShouldShowKeywordBubble()) {"
      done_layout = 1
      next
    }
    { print }
    END { if (!done_layout || !done_min_width) exit 3 }
  ' "$location" > "$work/edit"
  copy_changed "$work/edit" "$location"
fi

printf 'TMB search field and suggestion icons removed.\n'
