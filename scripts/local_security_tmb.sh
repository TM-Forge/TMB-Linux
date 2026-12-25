#!/usr/bin/env bash
# Lock local transport security and keep New Tab offline. Certificate errors
# remain overridable only through Chromium's explicit interstitial action.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB LOCAL SECURITY' "$0" "$@"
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
root="$(cd "$(dirname "$0")/.." && pwd)"
# The normal neutral site-info icon uses controls, including during navigation.
icons="$src/components/omnibox/browser/location_bar_model_util.cc"
sed_changed "$icons" 's/omnibox::kInfoIcon/omnibox::kPageInfoCustomIcon/g' 's/omnibox::kHttpChromeRefreshOldIcon/omnibox::kSecurePageInfoChromeRefreshOldIcon/g'
# Resolve New Tab locally before a search provider can return its remote homepage.
search="$src/chrome/browser/search/search.cc"
sed_changed "$search" 's/^bool IsURLAllowedForSupervisedUser(/[[maybe_unused]] bool IsURLAllowedForSupervisedUser(/'
sed_changed "$search" 's/^const TemplateURL[*] GetDefaultSearchProviderTemplateURL(/[[maybe_unused]] const TemplateURL* GetDefaultSearchProviderTemplateURL(/'
awk '
  /^  static NewTabURLDetails ForProfile\(Profile\* profile\) \{/ {
    print "  static NewTabURLDetails ForProfile(Profile* /*profile*/) {";
    print "    // TMB always opens its bundled blank page; no search-provider NTP.";
    print "    return NewTabURLDetails(";
    print "        GURL(chrome::kChromeUINewTabPageThirdPartyURL), NEW_TAB_URL_VALID);";
    skip=1; next;
  }
  skip && /^  }$/ {print; skip=0; next}
  !skip {print}
  END {if(skip) exit 3}
' "$search" > "$work/edit"
copy_changed "$work/edit" "$search"
# Precedence above profile values locks these settings for existing profiles too.
# TMB's own network throttle (port_policy_tmb.sh) is the single gate: HTTPS on
# port 443 is allowed by default and every other origin must be added to the
# explicit allowlist. The browser-level HTTPS-Only/HTTPS-First upgrades are
# therefore switched off, otherwise an allowed http/ws origin would be blocked
# before the throttle could see it.
prefs="$src/chrome/browser/prefs/chrome_command_line_pref_store.cc"
if ! grep -Fq 'TMB locked strict local transport security.' "$prefs" &&
   ! grep -Fq 'TMB routes transport security through its own network policy.' "$prefs"; then
  sed_changed "$prefs" '/  \/\/ TMB locked local privacy and removed-feature preferences\./i\  // TMB routes transport security through its own network policy.\n  SetValue("https_only_mode_enabled", base::Value(false), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);\n  SetValue("https_first_mode_incognito_enabled", base::Value(false), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);\n  SetValue("https_first_balanced_mode_enabled", base::Value(false), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);\n  SetValue("ssl.error_override_allowed", base::Value(true), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);'
fi
# Upgrade trees built with the earlier forced HTTPS-Only block: drop the
# browser-level upgrade so TMB's allowlist is the only gate.
sed_changed "$prefs" \
  's|// TMB locked strict local transport security\.|// TMB routes transport security through its own network policy.|' \
  's/SetValue("https_only_mode_enabled", base::Value(true)/SetValue("https_only_mode_enabled", base::Value(false)/' \
  's/SetValue("https_first_mode_incognito_enabled", base::Value(true)/SetValue("https_first_mode_incognito_enabled", base::Value(false)/'
# Upgrade Chromium source trees that already have the locked pref from an
# earlier build, where TMB had disabled the explicit certificate override.
sed_changed "$prefs" 's/SetValue("ssl.error_override_allowed", base::Value(false)/SetValue("ssl.error_override_allowed", base::Value(true)/'
# CookieControlsMode 1 is block-third-party; keep first-party login cookies usable.
sed_changed "$prefs" 's/SetValue("profile.cookie_controls_mode", base::Value([0-9])/SetValue("profile.cookie_controls_mode", base::Value(1)/'
privacy="$src/chrome/browser/resources/settings/privacy_page/privacy_page.html.ts"
sed_changed "$privacy" '/^  <cr-link-row id="thirdPartyCookiesLinkRow"/,/^  <\/cr-link-row>/d' '/^  <cr-link-row id="securityLinkRow"/,/^  <\/cr-link-row>/d'
privacy_ts="$src/chrome/browser/resources/settings/privacy_page/privacy_page.ts"
sed_changed "$privacy_ts" '/^    siteSettingsLinkRow: CrLinkRowElement,$/d; /^    securityLinkRow: CrLinkRowElement,$/d'
printf 'TMB local blank NTP, neutral controls icon and locked local security applied.\n'
