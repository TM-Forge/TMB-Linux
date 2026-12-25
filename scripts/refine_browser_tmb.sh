#!/usr/bin/env bash
# Reproducible fixes from the Settings and browser screenshots of 2026-10-15.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB REFINE BROWSER' "$0" "$@"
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
# Google websites and their dependencies remain usable; browser telemetry is
# disabled at its source. Ad/tracker filtering still uses the local rules.
privacy="$src/net/url_request/tmb_privacy_filter.h"
sed_changed "$privacy" '/^inline bool IsGoogleEndpoint(/,/^}/d' '/  if (IsGoogleEndpoint(host)) return true;/d'

# Remove the requested sections through native Settings visibility and routing.
sed_changed "$src/chrome/browser/resources/settings/page_visibility.ts" \
  's/appearance: true,/appearance: false,/' \
  's/onStartup: true,/onStartup: false,/' \
  's/system: true,/system: false,/'
settings="$src/chrome/browser/resources/settings/settings_ui/settings_ui.html.ts"
if ! grep -Fq '.showSearch="${false}"' "$settings"; then
  sed_changed "$settings" '/<cr-toolbar id="toolbar"/a\    .showSearch="${false}"'
fi
settings_ts="$src/chrome/browser/resources/settings/settings_ui/settings_ui.ts"
sed_changed "$settings_ts" \
  '/^  override handleFindShortcut(modalContextOpen: boolean) {/,/^  }/c\  override handleFindShortcut() {\n    // TMB Settings has no search field or search shortcut.\n    return false;\n  }' \
  '/^  override searchInputHasFocus() {/,/^  }/c\  override searchInputHasFocus() {\n    return false;\n  }'

# Brand user-facing network error messages and all of their translations.
while IFS= read -r -d '' file; do
  if grep -q 'Chromium' "$file"; then
    sed_changed "$file" '/Copyright/!s/Chromium/TMB/g'
  fi
done < <(find "$src/components" -maxdepth 1 -type f -name '*chromium*strings*.grd' -print0)
while IFS= read -r -d '' file; do
  if grep -q 'Chromium' "$file"; then
    sed_changed "$file" '/Copyright/!s/Chromium/TMB/g'
  fi
done < <(find "$src/components/strings" -maxdepth 1 -type f -name 'components_chromium_strings_*.xtb' -print0)

# Retain certificate/security warnings; remove only the normal secure-info row.
page_info="$src/chrome/browser/ui/views/page_info/page_info_main_view.cc"
if ! grep -Fq 'TMB omits the redundant secure-connection row.' "$page_info"; then
  awk '
    /    \/\/ base::Unretained\(navigation_handler_\) is safe/ {buffer=$0; buffering=1; next}
    buffering && /    connection_button_ = security_container_view_->AddChildViewRaw/ {
      print "    // TMB omits the redundant secure-connection row.";
      buffer=""; buffering=0; skip=1; next;
    }
    buffering {buffer=buffer "\n" $0; next}
    skip && /views::style::STYLE_BODY_3_MEDIUM, kColorPageInfoForeground\);/ {skip=0; done=1; next}
    skip {next}
    {print}
    END {if(!done || skip || buffering) exit 3}
  ' "$page_info" > "$work/edit"
  copy_changed "$work/edit" "$page_info"
fi
sed_changed "$src/chrome/browser/ui/views/page_info/page_info_main_view.h" \
  '/  \/\/ The button that opens the "Connection" subpage\./,+2d'
sed_changed "$page_info" '/^  connection_button_ = nullptr;$/d'
if ! grep -Fq 'TMB hides an empty secure-information container.' "$page_info"; then
  sed_changed "$page_info" '/  security_container_view_->RemoveAllChildViews();/a\  // TMB hides an empty secure-information container.\n  security_container_view_->SetVisible(\n      identity_info.safe_browsing_status ==\n          PageInfo::SAFE_BROWSING_STATUS_WARNABLE_SUSPICIOUS_SITE ||\n      security_description->summary_style != SecuritySummaryColor::GREEN);'
fi

# Center favicons with the title rather than aligning them to the content top.
tab="$src/chrome/browser/ui/views/tabs/tab.cc"
if ! grep -Fq 'TMB vertically centers every favicon with the tab title.' "$tab"; then
  sed_changed "$tab" '/    favicon_bounds.set_size(icon_->GetPreferredSize());/a\    // TMB vertically centers every favicon with the tab title.\n    favicon_bounds.set_y(contents_rect.y() +\n                         Center(contents_rect.height(), favicon_bounds.height()));'
fi

# Keep a desktop-compatible UA and engine brand alongside the TMB identity.
# These are protocol compatibility tokens, not visible product labels.
ua="$src/components/embedder_support/user_agent_utils.cc"
cat > "$work/ua_product" <<'CPP'
std::string GetProductAndVersion() {
  // TMB desktop web compatibility: expose the Chrome token and TMB product.
  const std::string version =
      base::FeatureList::IsEnabled(blink::features::kReduceUserAgentMinorVersion)
          ? base::StrCat({version_info::GetMajorVersionNumber(), ".0.0.0"})
          : std::string(version_info::GetVersionNumber());
  return base::StrCat({"Chrome/", version, " TMB/", version});
}
CPP
rewrite "$ua" 'std::string GetProductAndVersion() {' 'TMB desktop web compatibility: expose the Chrome token and TMB product.' "$work/ua_product"
sed_changed "$ua" \
  's/blink::UserAgentBrandVersion chromium_bv = {"TMB", version};/blink::UserAgentBrandVersion chromium_bv = {"Chromium", version};/' \
  's/^  std::optional<std::string> brand;$/  std::optional<std::string> brand = "TMB";/'
printf 'TMB Settings sections/search and secure-info row removed; Google web access restored; desktop-compatible UA and centered tab icons applied.\n'
