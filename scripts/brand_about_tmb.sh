#!/usr/bin/env bash
# Apply TMB-specific About page and fixed dark appearance changes.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB BRAND ABOUT' "$0" "$@"
fi
src="${1:?usage: brand_about_tmb.sh chromium-src}"

strings="$src/chrome/app/settings_chromium_strings.grdp"
about_html="$src/chrome/browser/resources/settings/about_page/about_page.html.ts"
about_ts="$src/chrome/browser/resources/settings/about_page/about_page.ts"
appearance_html="$src/chrome/browser/resources/settings/appearance_page/appearance_page.html.ts"
theme_service="$src/chrome/browser/themes/theme_service.cc"

for file in "$strings" "$about_html" "$about_ts" "$appearance_html" "$theme_service"; do
  [[ -f "$file" ]] || { printf 'error: missing Chromium source file: %s\n' "$file" >&2; exit 1; }
done

# The About page label is conditional in Chromium's strings file, so update
# both Chromium and Chrome-for-Testing variants to the TMB product name.
sed -i '/<message name="IDS_SETTINGS_ABOUT_PROGRAM"/,/<\/message>/ { s/About Chrome for Testing/About TMB/; s/About Chromium/About TMB/; }' "$strings"

# Load the stable, TMB-branded product resource instead of selecting a channel
# logo (which can still resolve to Chromium branding).
sed -i 's|tmb://theme/current-channel-logo@1x|tmb://theme/IDR_PRODUCT_LOGO_32@1x|; s|tmb://theme/current-channel-logo@2x|tmb://theme/IDR_PRODUCT_LOGO_32@2x|' "$about_html"

# Remove the Chromium help row and its now-unused click handler.
sed -i '/id="help"/,/aboutGetHelpUsingChrome/d' "$about_html"
sed -i '/^  protected onHelpClick_() {$/,/^  }$/d' "$about_ts"

# The theme picker and light/dark/system selector are hidden from Settings.
sed -i '/id="themeRow"/{n;s/?hidden="${!this.pageVisibility_.setTheme}">/hidden>/;}' "$appearance_html"
sed -i '/<div id="colorSchemeModeRow" class="cr-row"/{n;s/?hidden="${!this.showColorSchemeMode_()}">/hidden>/;}' "$appearance_html"

# Persist dark as the new-profile default, and enforce it even when an older
# profile or theme sync contains a different browser color-scheme preference.
sed -i 's/std::to_underlying(ThemeService::BrowserColorScheme::kSystem));/std::to_underlying(ThemeService::BrowserColorScheme::kDark));/' "$theme_service"
sed -i '/^ThemeService::BrowserColorScheme ThemeService::GetBrowserColorScheme() const {$/,/^}/c\ThemeService::BrowserColorScheme ThemeService::GetBrowserColorScheme() const {\n  // TMB always uses dark browser colors.\n  return BrowserColorScheme::kDark;\n}' "$theme_service"
