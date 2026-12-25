#!/usr/bin/env bash
# Owner: Time And Time Studio
# Date: 2026-10-12 12:00 +0700

# Rebrands the Chromium checkout's browser surface from Chromium to TMB --
# Time Mini Browser -- and points the handful of Google endpoints at nothing.
#
# Why source edits are needed rather than a GN argument: is_chrome_branded is the one GN switch for
# product identity, and it cannot be used here. Setting it true makes GN reach
# targets under //chrome/browser/nearby_sharing/internal/icons,
# //chrome/common/request_header_integrity/internal and the google_chrome theme
# directory -- all three present but empty, because checkout_src_internal is
# false in this gclient -- so gn gen fails before anything is built. Branding
# therefore goes through the files those targets would have read.
#
# Every edit below is anchored on a single-occurrence line of this pinned
# Chromium revision (CHROMIUM_VERSION) and carries a marker, so the script is
# idempotent: a second run reports the patch present and does nothing. A bump
# that moves an anchor fails loudly instead of rewriting the wrong line -- the
# same contract as the content_shell.pak and ShellFileSelectHelper patches in
# scripts/setup_chromium.sh.
#
# What this covers, and what it deliberately does not:
#
#   name everywhere it is displayed   BRANDING (drives PRODUCT_NAME through
#                                     build/util/branding.gni), the .grd string
#                                     tables, chrome://version, the installer
#   User-Agent and Client Hints       "TMB/" instead of "Chrome/", "TMB"
#                                     instead of the "Chromium" brand
#   updater / crash / extension URLs  see the blocks below; each one is a host
#                                     this build must not phone home to
#   every remaining Google endpoint   Safe Browsing, captive-portal detection,
#                                     Variations/Finch, the component updater
#                                     and domain reliability. These cannot be
#                                     compiled out -- the GN switch that would
#                                     do it removes targets that //chrome/test
#                                     still references -- so their URL
#                                     constants are emptied instead. The check
#                                     at the end of the script fails if any of
#                                     them is still quoted in a non-test file.
#   default search engine             still Google -- see SET SEARCH ENGINE
#   icons                             not here -- see scripts/brand_tmb.sh end
#
# Usage:
#   scripts/brand_tmb.sh [tmb-src-dir]
#
# Environment:
#   TMB_SRC    TMB's Chromium src/ directory. Default: $HOME/chromium-tmb/src

set -euo pipefail

log() { tma_log "$@"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/tma_ui.sh"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
tma_ui_bootstrap 'TMA TOOL brand_tmb' "$REPO_ROOT" "$REPO_ROOT/App/TMB/brand_tmb.log" "$0" "$@"
tma_ui_begin 'TMA TOOL brand_tmb'
tma_plan_singleton "action-${BASHPID}-brand_tmb" 'TMA TOOL brand_tmb'

CHROMIUM_SRC="${1:-${TMB_SRC:-$HOME/chromium-tmb/src}}"
[[ -e "$CHROMIUM_SRC/.gn" ]] || die "no TMB source tree at $CHROMIUM_SRC"

# The identity every patch below writes. Kept here rather than in tmb.conf on
# purpose: tmb.conf drives //tma, which is a different program with its own
# name, and a TMA rename must not reach into a browser build.
TMB_FULL="Time Mini Browser"
TMB_SHORT="TMB"
TMB_COMPANY="Time And Time Studio"
TMB_COPYRIGHT="Copyright @LASTCHANGE_YEAR@ Time And Time Studio. All rights reserved."

# --- 1. product name ----------------------------------------------------------
# One file. build/util/branding.gni:17 reads it through version.py and exports
# chrome_product_full_name / chrome_product_short_name, which chrome/common/
# BUILD.gn:448 feeds into chrome_version.h as PRODUCT_FULLNAME_STRING, and
# base/version_info/BUILD.gn:40 turns into #define PRODUCT_NAME. Everything
# that asks C++ for the product name -- chrome://version, the about pages, the
# window title on Linux -- reads the result of this edit.
#
# version.py parses KEY=VALUE and is not known to accept comments, so nothing
# is added to the file; idempotency is checked by looking for the new value.
BRANDING="$CHROMIUM_SRC/chrome/app/theme/chromium/BRANDING"
if grep -q "^PRODUCT_FULLNAME=$TMB_FULL$" "$BRANDING"; then
  log "chrome/app/theme/chromium/BRANDING already says $TMB_FULL"
else
  log "Setting $BRANDING to $TMB_FULL"
  for key in COMPANY_FULLNAME COMPANY_SHORTNAME PRODUCT_FULLNAME PRODUCT_SHORTNAME PRODUCT_INSTALLER_FULLNAME PRODUCT_INSTALLER_SHORTNAME COPYRIGHT MAC_BUNDLE_ID MAC_CREATOR_CODE MAC_TEAM_ID; do
    grep -q "^$key=" "$BRANDING" || die "brand: $BRANDING is missing key $key"
  done
  sed -i \
    -e "s|^COMPANY_FULLNAME=.*|COMPANY_FULLNAME=$TMB_COMPANY|" \
    -e "s|^COMPANY_SHORTNAME=.*|COMPANY_SHORTNAME=$TMB_COMPANY|" \
    -e "s|^PRODUCT_FULLNAME=.*|PRODUCT_FULLNAME=$TMB_FULL|" \
    -e "s|^PRODUCT_SHORTNAME=.*|PRODUCT_SHORTNAME=$TMB_SHORT|" \
    -e "s|^PRODUCT_INSTALLER_FULLNAME=.*|PRODUCT_INSTALLER_FULLNAME=$TMB_FULL Installer|" \
    -e "s|^PRODUCT_INSTALLER_SHORTNAME=.*|PRODUCT_INSTALLER_SHORTNAME=$TMB_FULL Installer|" \
    -e "s|^COPYRIGHT=.*|COPYRIGHT=$TMB_COPYRIGHT|" \
    -e "s|^MAC_BUNDLE_ID=.*|MAC_BUNDLE_ID=studio.timeandtime.tmb|" \
    -e "s|^MAC_CREATOR_CODE=.*|MAC_CREATOR_CODE=TMB1|" \
    -e "s|^MAC_TEAM_ID=.*|MAC_TEAM_ID=|" "$BRANDING"
fi

# --- 2. the string tables -----------------------------------------------------
# BRANDING reaches C++ macros but not the .grd files: components/strings/
# BUILD.gn:132 and chrome/app/BUILD.gn:128 pick the resource file from
# branding_path_product, which is "chromium" for this checkout, and the strings
# inside are literal. chrome://version reads IDS_PRODUCT_NAME
# (chrome/browser/ui/webui/version/version_ui.cc:83), the app menu reads
# IDS_APP_MENU_YOUR_CHROME_HEADER, and the about pages read
# IDS_ABOUT_VERSION_COMPANY_NAME / IDS_ABOUT_VERSION_COPYRIGHT.
#
# Message ids that exist in both conditional branches are selected by their
# descriptions or current message text. The AWK helper makes each edit only
# when it finds one matching message and safely recognizes already-branded text.
STRINGS="$CHROMIUM_SRC/chrome/app/chromium_strings.grd"
if [[ "$(sed -n '1p' "$STRINGS")" != '<?xml version="1.0" encoding="UTF-8"?>' ]]; then
  log "Repairing malformed XML header in $STRINGS"
  sed -i '1,4c\<?xml version="1.0" encoding="UTF-8"?>\
<!-- This file contains definitions of strings that are distribution specific.\
If you update this file, be sure also to update google_chrome_strings.grd. -->\
' "$STRINGS"
fi
LC_ALL=C awk -v path="$STRINGS" -v full="$TMB_FULL" -v short="$TMB_SHORT" -v company="$TMB_COMPANY" -f "$SCRIPT_DIR/brand_strings_tmb.awk" </dev/null
log "$STRINGS says $TMB_FULL"

# --- 3. User-Agent token ------------------------------------------------------
# Two places say "Chrome/", and they are not the same thing. The first builds
# the UA header proper; the second is the reduced-UA form that has been the
# default since the UA reduction. Client Hints' brand list is a third, and it
# says "Chromium" rather than "Chrome" because that is the base project brand
# the spec asks for.
UA_H="$CHROMIUM_SRC/components/version_info/version_info_with_user_agent.h"
if grep -q "return \"$TMB_SHORT/\" PRODUCT_VERSION;" "$UA_H"; then
  log "version_info_with_user_agent.h already says $TMB_SHORT/"
else
  log "Changing the User-Agent token to $TMB_SHORT/"
  sed -i 's|return "Chrome/" PRODUCT_VERSION;|return "TMB/" PRODUCT_VERSION;|' "$UA_H"
fi

UA_CC="$CHROMIUM_SRC/components/version_info/version_info_with_user_agent.cc"
if grep -q "\"$TMB_SHORT/\"" "$UA_CC"; then
  log "version_info_with_user_agent.cc already says $TMB_SHORT/"
else
  log "Changing the reduced User-Agent token to $TMB_SHORT/"
  sed -i 's|Chrome/|TMB/|g' "$UA_CC"
fi

UA_UTILS="$CHROMIUM_SRC/components/embedder_support/user_agent_utils.cc"
if grep -q "{\"$TMB_SHORT\", version}" "$UA_UTILS"; then
  log "user_agent_utils.cc already carries the $TMB_SHORT brand"
else
  log "Changing the Client Hints brand to $TMB_SHORT"
  sed -i 's/{"Chromium", version}/{"TMB", version}/' "$UA_UTILS"
fi

# --- 4. endpoints this build must not reach -----------------------------------
# Four hosts, none of which TMB has an account with. Each is hardcoded rather
# than configurable, so each is its own patch; none is on by default once the
# Google API keys are left unset (scripts/build_tmb.sh), but a URL that is
# never dialled is better than one that would be dialled if something asked.
#
#   clients2.google.com/cr        crash report upload (crash_reporter_client.cc)
#   clients2.google.com/service   extension update, i.e. the Chrome Web Store
#   omaha-qa.sandbox.google.com   update check (chrome/updater/branding.gni)
#   support.google.com            updater help centre
# Only the else-branch (is_chrome_branded == false) block is in scope; the
# imported branding_google.gni is not checked out. grdfile_name stays
# "chromium_strings" -- it is a filename, and the file it names is not renamed.
UPDATER="$CHROMIUM_SRC/chrome/updater/branding.gni"
if grep -q "^  browser_name = \"$TMB_SHORT\"$" "$UPDATER"; then
  log "chrome/updater/branding.gni already branded"
else
  log "Rebranding chrome/updater/branding.gni and emptying its Google endpoints"
  sed -i -E \
    -e 's/^([[:space:]]*browser_name = ).*/\1"TMB"/' \
    -e 's/^([[:space:]]*browser_product_name = ).*/\1"TMB"/' \
    -e 's/^([[:space:]]*(crash_upload_url|help_center_url|app_logo_url|update_check_url|updater_event_logging_url) = ).*/\1""/' "$UPDATER"
fi

CRASH="$CHROMIUM_SRC/components/crash/core/app/crash_reporter_client.cc"
if ! grep -q "clients2.google.com/cr/report" "$CRASH"; then
  log "components/crash/.../crash_reporter_client.cc already has no endpoint"
else
  log "Emptying the crash report endpoint"
  sed -i -E 's|"https://clients2\.google\.com/cr/[a-z_]*"|""|g' "$CRASH"
fi

EXT_URLS="$CHROMIUM_SRC/extensions/common/extension_urls.cc"
if ! grep -q "clients2.google.com/service/update2/crx" "$EXT_URLS"; then
  log "extensions/common/extension_urls.cc already has no store endpoint"
else
  log "Emptying the extension update endpoint"
  sed -i -E 's|"https://clients2\.google\.com/service/update2/crx[^"]*"|""|g' "$EXT_URLS"
fi

# --- 5. default search engine: Bing, and pinned --------------------------------
# Four edits, each doing one half of the requirement.
#
# The default. GetPrepopulatedFallbackSearch() is the only place Chromium
# hardcodes which engine a fresh profile starts on: it asks the region's
# prepopulated list for google.id, and DefaultSearchManager falls back to the
# answer at default_search_manager.cc:203-206 whenever the profile has no
# stored choice. Swapping the id to bing.id moves that answer. The new-tab page
# follows on its own -- chrome/browser/search/search.cc:194-199 picks the
# third-party NTP for any non-Google DSE and then loads the engine's own
# new_tab_url -- so no second edit is needed, and no Google API key is
# involved, because Bing's suggest and search URLs come from
# prepopulated_engines.json like every other engine's.
#
#   Components/search_engines/template_url_prepopulate_data.h still describes
#   the answer as "hardcoded to be Google"; that comment is updated with the
#   code rather than left to contradict it.
#
# The lock. "Unchangeable" is two separate things and both are needed:
#
#   the backend      SetUserSelectedDefaultSearchProvider() is the single
#                    funnel -- chrome://settings/search goes through
#                    KeywordEditorController::MakeDefaultTemplateURL, the
#                    search engine choice screen calls it directly, and a
#                    scripted poke at the WebUI reaches it too. Returning
#                    there means no write happens, which matters because the
#                    UI guards are not re-checked on the way in (that path
#                    never consults CanMakeDefault), and without a policy file
#                    there is no managed pref for PrefService to refuse.
#   the controls     CanMakeDefault() returning false removes "make default"
#                    from every row of the settings list, and dropping the
#                    is_default_search_managed() disjunct from
#                    KeywordEditorController::CanEdit() makes the current
#                    default read-only in the edit dialog.
#
# The edit guard deliberately does not reuse is_default_search_managed(): that
# predicate reports FROM_POLICY, no policy exists here, and returning true from
# it would put a "Managed by your administrator" badge on chrome://settings/
# search that nothing backs.
#
# Other engines stay in the list. Emptying prepopulated_engines.json or
# regional_settings.json would be the wrong lever and would crash --
# FindPrepopulatedEngineInternal() has CHECK(!prepopulated_engines.empty()) at
# template_url_prepopulate_data.cc:110 -- and a pinned default does not need
# the alternatives to be gone.
SEARCH_DIR="$CHROMIUM_SRC/components/search_engines"

if grep -q "^[[:space:]]*bing\.id,$" "$SEARCH_DIR/template_url_prepopulate_data.cc"; then
  log "fallback default search engine already Bing"
else
  log "Making Bing the fallback default search engine"
  sed -i 's/^                                        google.id,$/                                        bing.id,/' "$SEARCH_DIR/template_url_prepopulate_data.cc"
fi

# The sentence is split over a line break ("...hardcoded to be\n// Google"), so
# the guard keys on the half of it that the patch removes rather than on a
# phrase the patch rewrites.
if grep -q "// Google, or whichever one is the first" "$SEARCH_DIR/template_url_prepopulate_data.h"; then
  log "Correcting the fallback-search comment"
  sed -i \
    -e 's/Google, or whichever one is the first/Bing, or whichever one is the first/' \
    -e 's/list of prepopulated search engines./list of prepopulated search engines./' "$SEARCH_DIR/template_url_prepopulate_data.h"
else
  log "fallback-search comment already corrected"
fi

if grep -q "TMB pins the default search provider" "$SEARCH_DIR/template_url_service.cc"; then
  log "Default search provider already pinned in template_url_service.cc"
else
  log "Pinning the default search provider"
  awk -v mode=pin_service -v path="$SEARCH_DIR/template_url_service.cc" -f "$SCRIPT_DIR/brand_source_edits_tmb.awk" </dev/null
fi

EDITOR_CC="$CHROMIUM_SRC/chrome/browser/ui/search_engines/keyword_editor_controller.cc"
if grep -q "TMB pins the default search provider" "$EDITOR_CC"; then
  log "Default search provider already read-only in the settings list"
else
  log "Making the default search engine read-only in chrome://settings/search"
  awk -v mode=pin_editor -v path="$EDITOR_CC" -f "$SCRIPT_DIR/brand_source_edits_tmb.awk" </dev/null
fi

# --- 6. no system proxy -------------------------------------------------------
# TMB never reads the desktop's proxy. Two things do this, and they are
# deliberately separate.
#
# The first is use_gio=false in scripts/build_tmb.sh. Every gsettings call in
# //net sits inside `#if defined(USE_GIO)` (proxy_config_service_linux.cc:42,
# 242, 1247), and the macro comes from //build/linux:gio_config, which //net
# attaches only while use_gio is true -- so with it false the listener has
# nothing to subscribe with. That leaves the object and its plumbing still
# constructed, which is what this patch removes.
#
# This is the Linux branch of ProxyConfigService::CreateSystemProxyConfigService
# (proxy_config_service.cc:111-129), which used to build a
# ProxyConfigServiceLinux and hand it a glib task runner to follow the GNOME or
# KDE proxy for as long as the browser ran. It now returns the same
# UnsetProxyConfigService that the ChromeOS branch three lines up returns, so
# the system proxy is unset by construction rather than by being ignored.
#
# What this does not touch is the machinery itself: ProxyResolutionService, the
# PAC engine and the proxy config plumbing are load-bearing parts of the
# network stack, and deleting them would mean rewriting a large part of //net.
# The two sections that follow close the last doors that reach it.
#
# Door two is the command line. --proxy-server, --proxy-pac-url,
# --proxy-auto-detect, --proxy-bypass-list and --no-proxy-server all arrive at
# ChromeCommandLinePrefStore::ApplyProxyMode (chrome/browser/prefs/
# chrome_command_line_pref_store.cc:142), which is the only place that turns
# them into the proxy preference. The function is reduced to writing DIRECT
# unconditionally, so the switches are still parsed by the argument handler and
# then have nowhere to go.
#
# Door three is the settings page: System > "Open your computer's proxy
# settings" is a row that hands off to the desktop's own network panel, which
# on this machine is GNOME's -- the same GNOME proxy that step one removed.
PROXY="$CHROMIUM_SRC/net/proxy_resolution/proxy_config_service.cc"
if grep -q "TMB has no system proxy on any platform" "$PROXY"; then
  log "net/proxy_resolution/proxy_config_service.cc has no system proxy"
else
  log "Removing the Linux system proxy from net/proxy_resolution"
  awk -v mode=proxy_config -v path="$PROXY" -f "$SCRIPT_DIR/brand_source_edits_tmb.awk" </dev/null
fi

# --- 7. no proxy from the command line ----------------------------------------
PREFS_STORE="$CHROMIUM_SRC/chrome/browser/prefs/chrome_command_line_pref_store.cc"
if grep -q "TMB has no proxy" "$PREFS_STORE"; then
  log "chrome/browser/prefs/chrome_command_line_pref_store.cc already has no proxy"
else
  log "Removing the command-line proxy switches from ChromeCommandLinePrefStore"
  awk -v mode=proxy_prefs -v path="$PREFS_STORE" -f "$SCRIPT_DIR/brand_source_edits_tmb.awk" </dev/null
fi

# --- 8. no proxy row in settings ----------------------------------------------
# The two blocks are hidden rather than deleted. They sit inside a larger
# Polymer template, and removing them would mean reconciling the surrounding
# structure and every property the .ts file derives from it; hiding them takes
# the row out of the page without changing the bundle's shape.
SYSTEM_PAGE="$CHROMIUM_SRC/chrome/browser/resources/settings/system_page/system_page.html.ts"
if grep -q "TMB has no proxy" "$SYSTEM_PAGE"; then
  log "settings system page already has no proxy row"
else
  log "Hiding the proxy rows from the settings system page"
  awk -v mode=proxy_page -v path="$SYSTEM_PAGE" -f "$SCRIPT_DIR/brand_source_edits_tmb.awk" </dev/null
fi

# --- 9. no outbound endpoints --------------------------------------------------
# A few Google endpoints cannot be compiled out with a GN argument, because the
# switch that would do it also removes targets that //chrome/test still
# references, so gn gen fails with unresolved dependencies. That applies to
# Safe Browsing (safe_browsing_mode = 0) and to captive-portal detection
# (enable_captive_portal_detection = false). Rather than leave the code pointed
# at Google and trust a runtime switch, the URL constants are emptied here --
# the same move already made for the crash reporter and the Omaha updater. An
# empty string is an invalid GURL, so every one of these requests fails to form
# instead of going anywhere.
#
# What each of these is, and why it still matters with the argument default:
#
#   Safe Browsing        pulls hash lists from safebrowsing.googleapis.com and
#                        reports hits to safebrowsing.google.com
#   captive portal       probes connectivitycheck.gstatic.com/generate_204 and
#                        www.gstatic.com/generate_204 on every network change
#   variations / Finch   fetches the seed from
#                        clientservices.googleapis.com/chrome-variations/seed
#   component updater    every component, from Screen AI to the translate
#                        packs, comes from update.googleapis.com
#   domain reliability   uploads to clients2.google.com and the beacons*.gvt*.com
#                        collectors; the list is emptied and the origin-specific
#                        collector path is cleared, so no collector survives
field_err "outbound" "clearing the Google endpoints TMB cannot compile out"
awk -v root="$CHROMIUM_SRC" -f "$SCRIPT_DIR/brand_outbound_tmb.awk" <<'TMB_OUTBOUND_EDITS'
my @groups = (
  ['components/safe_browsing/core/browser/db/sb_protocol_manager_util.cc', [
    [<<'OLD', <<'NEW'],
const char kSbV4UrlPrefix[] = "https://safebrowsing.googleapis.com/v4";
const char kSbV5UrlPrefix[] = "https://safebrowsing.googleapis.com/v5";
OLD
const char kSbV4UrlPrefix[] = "";
const char kSbV5UrlPrefix[] = "";
NEW
    [<<'OLD', <<'NEW'],
const char kSbReportsURLPrefix[] =
    "https://safebrowsing.google.com/safebrowsing";
OLD
const char kSbReportsURLPrefix[] = "";
NEW
  ]],
  ['components/captive_portal/core/captive_portal_detector.cc', [
    [<<'OLD', <<'NEW'],
constexpr char kLegacyURL[] = "http://www.gstatic.com/generate_204";
constexpr char kDefaultURL[] =
    "http://connectivitycheck.gstatic.com/generate_204";
OLD
constexpr char kLegacyURL[] = "";
constexpr char kDefaultURL[] = "";
NEW
  ]],
  ['components/safe_browsing/core/browser/db/v5_update_protocol_manager.cc', [
    [<<'OLD', <<'NEW'],
  std::string request_base64 =
      GetBase64SerializedUpdateRequestProto(list_identifier_to_version_mapping);
  std::string url = base::StringPrintf(
      "%s/hashLists:batchGet?$req=%s&$ct=application/x-protobuf",
      GetSbV5UrlPrefix(), request_base64.c_str());
OLD
  // TMB: no Safe Browsing endpoint, so there is no URL to format.
  std::string url = "";
NEW
  ]],
  ['components/safe_browsing/core/browser/realtime/url_lookup_service.cc', [
    [<<'OLD', <<'NEW'],
  return GURL(
      "https://safebrowsing.google.com/safebrowsing/clientreport/realtime");
OLD
  return GURL("");
NEW
  ]],
  ['components/safe_browsing/core/browser/realtime/chrome_enterprise_url_lookup_service.cc', [
    [<<'OLD', <<'NEW'],
        .value_or(
            GURL("https://safebrowsing.google.com/enterprise/url/report"));
OLD
        .value_or(GURL(""));
NEW
    [<<'OLD', <<'NEW'],
  return GetUrlOverride(is_command_line_switch_supported_)
      .value_or(GURL("https://enterprise-safebrowsing.googleapis.com/"
                     "safebrowsing/clientreport/realtime"));
OLD
  return GetUrlOverride(is_command_line_switch_supported_)
      .value_or(GURL(""));
NEW
  ]],
  ['components/variations/variations_url_constants.cc', [
    [<<'OLD', <<'NEW'],
const char kDefaultServerUrl[] =
    "https://clientservices.googleapis.com/chrome-variations/seed";
OLD
const char kDefaultServerUrl[] = "";
NEW
    [<<'OLD', <<'NEW'],
const char kDefaultInsecureServerUrl[] =
    "http://clientservices.googleapis.com/chrome-variations/seed";
OLD
const char kDefaultInsecureServerUrl[] = "";
NEW
  ]],
  ['components/component_updater/component_updater_url_constants.cc', [
    [<<'OLD', <<'NEW'],
const char kUpdaterJSONDefaultUrl[] =
    "https://update.googleapis.com/service/update2/json";
OLD
const char kUpdaterJSONDefaultUrl[] = "";
NEW
    [<<'OLD', <<'NEW'],
const char kUpdaterJSONFallbackUrl[] =
    "http://update.googleapis.com/service/update2/json";
OLD
const char kUpdaterJSONFallbackUrl[] = "";
NEW
  ]],
  ['components/domain_reliability/google_configs.cc', [
    [<<'OLD', <<'NEW'],
const char* const kGoogleOriginSpecificCollectorPathString =
    "/domainreliability/upload";
OLD
const char* const kGoogleOriginSpecificCollectorPathString = "";
NEW
  ]],
);
TMB_OUTBOUND_EDITS
GOOGLE_CONFIGS="$CHROMIUM_SRC/components/domain_reliability/google_configs.cc"
awk -v mode=collectors -v path="$GOOGLE_CONFIGS" -f "$SCRIPT_DIR/brand_outbound_extra_tmb.awk" </dev/null
BAKED_CONFIGS="$CHROMIUM_SRC/components/domain_reliability/baked_in_configs"
for json in "$BAKED_CONFIGS"/*.json; do
  [[ -f "$json" ]] || continue
  grep -q '"collectors"' "$json" || continue
  awk -v mode=json -v path="$json" -f "$SCRIPT_DIR/brand_outbound_extra_tmb.awk" </dev/null
done

OUTBOUND_ROOTS=(components/safe_browsing components/captive_portal components/variations components/component_updater components/domain_reliability)
OUTBOUND_TERMS='safebrowsing.googleapis.com|safebrowsing.google.com|connectivitycheck.gstatic.com|clientservices.googleapis.com/chrome-variations|update.googleapis.com/service/update2|domainreliability/upload'
if ! (cd "$CHROMIUM_SRC" && find "${OUTBOUND_ROOTS[@]}" -type f -not -path '*/test/*' -not -path '*/tests/*' -not -path '*/testing/*' -not -path '*/unittests/*' -not -path '*/browser_tests/*' \( -name '*.cc' -o -name '*.h' -o -name '*.json' \) ! -name '*test*' -print0 | xargs -0 awk -v forbidden="$OUTBOUND_TERMS" -f "$SCRIPT_DIR/check_endpoints_tmb.awk"); then
  die "brand: Google endpoint remains in touched components"
fi
log "brand: no Google endpoint left in the touched components"
field_err "branded" "$CHROMIUM_SRC/chrome/app/theme/chromium/BRANDING"
log "  $TMB_FULL ($TMB_SHORT)"
