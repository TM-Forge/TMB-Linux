#!/usr/bin/env bash
# Owner: Time And Time Studio
# Date: 2026-10-13 00:00 +0700

# Silences TMB's remaining Google traffic and removes the two product systems
# the owner does not want: page translation and multi-profile.
#
# Why this is a separate script from scripts/brand_tmb.sh: branding is about
# identity and can be expressed as a handful of string replacements. This one is
# about behaviour, and behaviour changes have to be read as a list of decisions
# rather than buried in a branding diff. Each group below is one decision.
#
# What it does, in order:
#
#   A  every Google URL constant that this build would still request on its own
#      is emptied. The list was derived from the linked binary, not from a guess
#      at the source: 620 Google-hosted strings survive in //chrome, of which
#      exactly seven are reachable without a user gesture, an enterprise policy,
#      a Google account, or an API key. Those seven are blanked here, together
#      with the rest of the same class so a flag change cannot revive them.
#
#   B  Google Translate is removed as a product surface. There is no GN switch
#      for it -- //chrome/browser depends on //chrome/browser/translate
#      unconditionally (chrome/browser/BUILD.gn:1051) -- so the offer, the
#      context-menu items, the app-menu row, the settings toggle and the
#      translate-internals page are switched off in place, and the URLs behind
#      them are emptied. Deleting the files would break gn gen, because
#      //chrome/test still references those targets.
#
#   C  multi-profile is removed as a product surface. The Profile and
#      ProfileManager object model stays -- it is load-bearing for //chrome --
#      but every affordance that creates, switches to or manages a second
#      profile is switched off, and sign-in is switched off with it, because a
#      profile menu with a dead "Sign in to Chrome" row is worse than none.
#
#   D  every Google URL the browser will request after a *user gesture* is
#      emptied: the ones group A missed because they wait for permission to be
#      granted, for a password to be generated, or for a side panel to open.
#      Group A was derived from what happens without the user; this group is
#      derived from what happens with them.
#
#   E  website notification permission requests are denied before they reach
#      the permission prompt UI. Other website permissions remain unchanged.
#
# Every edit is anchored on a single-occurrence line of the pinned Chromium
# revision and carries a marker, so the script is idempotent and a bump that
# moves an anchor fails loudly instead of rewriting the wrong line.
#
# Usage:
#   scripts/silence_tmb.sh [tmb-src-dir]
#
# Environment:
#   TMB_SRC    TMB's Chromium src/ directory. Default: $HOME/chromium-tmb/src

set -euo pipefail

log() { tma_log "$@"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tma_ui.sh
source "$SCRIPT_DIR/tma_ui.sh"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
tma_ui_bootstrap 'TMA TOOL silence_tmb' "$REPO_ROOT" "$REPO_ROOT/App/TMB/silence_tmb.log" "$0" "$@"
tma_ui_begin 'TMA TOOL silence_tmb'
tma_plan_singleton "action-${BASHPID}-silence_tmb" 'TMA TOOL silence_tmb'

CHROMIUM_SRC="${1:-${TMB_SRC:-$HOME/chromium-tmb/src}}"
CHROMIUM_SRC="$(cd "$CHROMIUM_SRC" 2>/dev/null && pwd)" \
  || die "no TMB source tree at $CHROMIUM_SRC"
[[ -e "$CHROMIUM_SRC/.gn" ]] || die "no TMB source tree at $CHROMIUM_SRC"

awk -v root="$CHROMIUM_SRC" -f "$SCRIPT_DIR/silence_tmb.awk" <<'TMB_SILENCE_EDITS'
$edits = [
  [
    "components/permissions/permission_request_manager.cc",
    "#include \"components/permissions/permission_request_manager.h\"",
    "#include \"components/permissions/permission_request_manager.h\"\n#include \"components/permissions/request_type.h\"",
    "#include \"components/permissions/request_type.h\""
  ],
  [
    "components/permissions/permission_request_manager.cc",
    "  if (base::CommandLine::ForCurrentProcess()->HasSwitch(\n          switches::kDenyPermissionPrompts)) {\n    request->PermissionDenied();\n    return;\n  }",
    "  if (request->request_type() == RequestType::kNotifications) {\n    request->PermissionDenied();\n    return;\n  }\n\n  if (base::CommandLine::ForCurrentProcess()->HasSwitch(\n          switches::kDenyPermissionPrompts)) {\n    request->PermissionDenied();\n    return;\n  }",
    "if (request->request_type() == RequestType::kNotifications)"
  ],
  [
    "components/network_time/network_time_tracker.cc",
    "#if BUILDFLAG(IS_CHROMEOS) || BUILDFLAG(IS_IOS)\nBASE_FEATURE(kNetworkTimeServiceQuerying, base::FEATURE_DISABLED_BY_DEFAULT);\n#else\nBASE_FEATURE(kNetworkTimeServiceQuerying, base::FEATURE_ENABLED_BY_DEFAULT);\n#endif",
    "#if 1  // TMB: no time service. Nothing queries clients2.google.com.\nBASE_FEATURE(kNetworkTimeServiceQuerying, base::FEATURE_DISABLED_BY_DEFAULT);\n#else\nBASE_FEATURE(kNetworkTimeServiceQuerying, base::FEATURE_ENABLED_BY_DEFAULT);\n#endif",
    ""
  ],
  [
    "components/autofill/core/browser/crowdsourcing/autofill_crowdsourcing_manager.cc",
    "constexpr char kDefaultAutofillServerURL[] =\n    \"https://content-autofill.googleapis.com/\";",
    "constexpr char kDefaultAutofillServerURL[] = \"\";",
    ""
  ],
  [
    "components/translate/core/browser/translate_ranker_impl.cc",
    "BASE_FEATURE(kTranslateRankerQuery, base::FEATURE_ENABLED_BY_DEFAULT);\nBASE_FEATURE(kTranslateRankerEnforcement, base::FEATURE_ENABLED_BY_DEFAULT);",
    "BASE_FEATURE(kTranslateRankerQuery, base::FEATURE_DISABLED_BY_DEFAULT);\nBASE_FEATURE(kTranslateRankerEnforcement, base::FEATURE_DISABLED_BY_DEFAULT);",
    ""
  ],
  [
    "chrome/common/chrome_features.cc",
    "BASE_FEATURE(kSCTAuditingHashdance, base::FEATURE_ENABLED_BY_DEFAULT);",
    "BASE_FEATURE(kSCTAuditingHashdance, base::FEATURE_DISABLED_BY_DEFAULT);",
    ""
  ],
  [
    "chrome/browser/ssl/sct_reporting_service.cc",
    "constexpr char kSBSCTAuditingReportURL[] =\n    \"https://safebrowsing.google.com/safebrowsing/clientreport/\"\n    \"chrome-sct-auditing\";\n\nconstexpr char kHashdanceLookupQueryURL[] =\n    \"https://sctauditing-pa.googleapis.com/v1/knownscts/\"\n    \"length/\$1/prefix/\$2?key=\";",
    "constexpr char kSBSCTAuditingReportURL[] = \"\";\n\nconstexpr char kHashdanceLookupQueryURL[] = \"\";",
    ""
  ],
  [
    "chrome/browser/chrome_content_browser_client.cc",
    "  static const base::NoDestructor<GURL> kDefaultUrl(\n      \"https://www.google.com/search/warmup.html\");",
    "  static const base::NoDestructor<GURL> kDefaultUrl(\"\");",
    ""
  ],
  [
    "components/safe_browsing/core/browser/client_side_detection_service_base.cc",
    "\"https://sb-ssl.google.com/safebrowsing/clientreport/phishing\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/safe_browsing/download_protection/download_protection_delegate_desktop.cc",
    "\"https://sb-ssl.google.com/safebrowsing/clientreport/download\"",
    "\"https://download-protection.disabled.invalid/\"",
    "\"https://download-protection.disabled.invalid/\""
  ],
  [
    "components/safe_browsing/core/browser/password_protection/password_protection_service_base.cc",
    "\"https://sb-ssl.google.com/safebrowsing/clientreport/login\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/safe_browsing/incident_reporting/incident_report_uploader_impl.cc",
    "const char kSbIncidentReportUrl[] =\n    \"https://sb-ssl.google.com/safebrowsing/clientreport/incident\";",
    "const char kSbIncidentReportUrl[] = \"\";",
    "const char kSbIncidentReportUrl[] = \"\";"
  ],
  [
    "chrome/browser/safe_browsing/incident_reporting/incident_report_uploader_impl.cc",
    "legacy_api_url: \"https://sb-ssl.google.com/safebrowsing/clientreport/incident\"",
    "legacy_api_url: \"\"",
    "legacy_api_url: \"\""
  ],
  [
    "chrome/browser/safe_browsing/extension_telemetry/extension_telemetry_uploader.cc",
    "\"https://safebrowsing.google.com/safebrowsing/clientreport/crx-telemetry\"",
    "\"\"",
    ""
  ],
  [
    "components/enterprise/connectors/core/cloud_content_scanning/cloud_binary_upload_service_base.cc",
    "\"https://safebrowsing.google.com/safebrowsing/uploads/scan\"",
    "\"\"",
    ""
  ],
  [
    "components/enterprise/connectors/core/cloud_content_scanning/cloud_binary_upload_service_base.cc",
    "\"https://safebrowsing.google.com/safebrowsing/uploads/consumer\"",
    "\"\"",
    ""
  ],
  [
    "components/safe_browsing/core/common/features.cc",
    "\"https://ohttp-relay-safebrowsing-chrome.google.fastly-edge.com/\"",
    "\"\"",
    ""
  ],
  [
    "components/safe_browsing/core/common/features.cc",
    "\"https://www.gstatic.com/ohttp_gateway/hpke_public_keys/v1/sbc_prod\"",
    "\"\"",
    ""
  ],
  [
    "components/optimization_guide/core/hints/hints_manager.cc",
    "\"https://optimizationguide-pa.googleapis.com/v1:GetHints\"",
    "\"\"",
    ""
  ],
  [
    "components/optimization_guide/core/optimization_guide_features.cc",
    "\"https://optimizationguide-pa.googleapis.com/v1:GetModels\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/error_reporting/chrome_js_error_report_processor_nonchromeos.cc",
    "\"https://clients2.google.com/cr/report\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/error_reporting/chrome_js_error_report_processor_nonchromeos.cc",
    "\"https://clients2.google.com/cr/staging_report\"",
    "\"\"",
    ""
  ],
  [
    "google_apis/gcm/engine/gservices_settings.cc",
    "\"https://android.clients.google.com/checkin\"",
    "\"\"",
    ""
  ],
  [
    "google_apis/gcm/engine/gservices_settings.cc",
    "\"https://android.clients.google.com/c2dm/register3\"",
    "\"\"",
    ""
  ],
  [
    "components/password_manager/core/browser/leak_detection/leak_detection_request.h",
    "\"https://passwordsleakcheck-pa.googleapis.com/v1/leaks:lookupSingle\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/upgrade_detector/version_history_client.cc",
    "std::string GetChannelString() {",
    "[[maybe_unused]] std::string GetChannelString() {",
    ""
  ],
  [
    "chrome/browser/upgrade_detector/version_history_client.cc",
    "  return GURL(base::StringPrintf(\n      \"https://versionhistory.googleapis.com/v1/chrome/\"\n      \"platforms/\" CURRENT_PLATFORM\n      \"/channels/%s/versions/%s/releases/?order_by=endtime%%20desc&page_size=1\",\n      GetChannelString(), version.GetString()));",
    "  return GURL(\"\");",
    ""
  ],
  [
    "extensions/browser/cws_info_service.cc",
    "\"https://chromewebstore.googleapis.com/v2/items/-/storeMetadata:batchGet\"",
    "\"\"",
    ""
  ],
  [
    "components/policy/core/browser/browser_policy_connector.cc",
    "\"https://chromereporting-pa.googleapis.com/v1/events\"",
    "\"\"",
    ""
  ],
  [
    "components/policy/core/browser/browser_policy_connector.cc",
    "\"https://chromereporting-pa.googleapis.com/v1/record\"",
    "\"\"",
    ""
  ],
  [
    "components/permissions/prediction_service/prediction_common.h",
    "\"https://webpermissionpredictions.googleapis.com/v1:generatePredictions\"",
    "\"\"",
    ""
  ],
  [
    "chrome/common/chrome_features.cc",
    "\"https://www.google.com/chrome/hats/index_m129.html\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/preloading/prefetch/prefetch_service/chrome_prefetch_service_delegate.cc",
    "\"http://dns-tunnel-check.googlezip.net/connect\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/preloading/prefetch/prefetch_service/chrome_prefetch_service_delegate.cc",
    "\"http://tls-tunnel-check.googlezip.net/connect\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/preloading/prefetch/prefetch_service/chrome_prefetch_service_delegate.cc",
    "\"https://tunnel.googlezip.net/\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/chrome_content_browser_client.cc",
    "\"https://dns.google/resolve?type=txt&do=1&name=\"",
    "\"\"",
    ""
  ],
  [
    "components/safe_search_api/safe_search/safe_search_url_checker_client.cc",
    "\"https://safesearch.googleapis.com/v1:classify\"",
    "\"\"",
    ""
  ],
  [
    "services/image_annotation/image_annotation_service.cc",
    "\"https://ckintersect-pa.googleapis.com/v1/intersect/pixels\"",
    "\"\"",
    ""
  ],
  [
    "services/image_annotation/image_annotation_service.cc",
    "\"https://ckintersect-pa.googleapis.com/v1/intersect/langs\"",
    "\"\"",
    ""
  ],
  [
    "components/themes/ntp_background_service.cc",
    "\"https://clients3.google.com\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/ui/webui/side_panel/customize_chrome/wallpaper_search/wallpaper_search_handler.cc",
    "\"https://www.gstatic.com/chrome-wallpaper-search/\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/profiles/profile_avatar_downloader.cc",
    "\"https://www.gstatic.com/chrome/profile_avatars/\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/ui/webui/whats_new/whats_new_fetcher.cc",
    "\"https://www.google.com/chrome/whats-new/\"",
    "\"\"",
    ""
  ],
  [
    "components/optimization_guide/core/model_quality/model_quality_logs_uploader_service.cc",
    "\"https://chromemodelquality-pa.googleapis.com/v1:LogAiData\"",
    "\"https://model-quality.disabled.invalid/\"",
    "\"https://model-quality.disabled.invalid/\""
  ],
  [
    "chrome/browser/devtools/aida_service_handler.cc",
    "\"https://aida.googleapis.com\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/devtools/aida_client.h",
    "  static constexpr std::string_view kDoConversationUrl =\n      \"https://aida.googleapis.com/v1/aida:doConversation\";\n  static constexpr std::string_view kCompleteCodeUrl =\n      \"https://aida.googleapis.com/v1/aida:completeCode\";\n  static constexpr std::string_view kRegisterClientEventUrl =\n      \"https://aida.googleapis.com/v1:registerClientEvent\";",
    "  static constexpr std::string_view kDoConversationUrl = \"\";\n  static constexpr std::string_view kCompleteCodeUrl = \"\";\n  static constexpr std::string_view kRegisterClientEventUrl = \"\";",
    ""
  ],
  [
    "components/enterprise/connectors/core/service_provider_config.cc",
    "{\"https://safebrowsing.google.com/safebrowsing/uploads/scan\",\n     \"https://scan.webprotect-us.goog/uploads\",\n     \"https://scan.webprotect-eu.goog/uploads\"}",
    "{\"\",\n     \"\",\n     \"\"}",
    ""
  ],
  [
    "components/enterprise/connectors/core/service_provider_config.cc",
    ".url = \"https://safebrowsing.google.com/safebrowsing/uploads/scan\",",
    ".url = \"\",",
    ""
  ],
  [
    "components/security_interstitials/core/safe_browsing_loud_error_ui.cc",
    "// For malware interstitial pages, we link the problematic URL to Google's\n// diagnostic page.\nconst char kSbDiagnosticUrl[] =\n    \"https://transparencyreport.google.com/safe-browsing/search?url=%s\";",
    "// For malware interstitial pages, we link the problematic URL to Google's\n// diagnostic page. TMB removed the Google endpoint, so no URL remains\n// here.",
    "// diagnostic page. TMB removed the Google endpoint",
    ""
  ],
  [
    "components/security_interstitials/core/safe_browsing_loud_error_ui.cc",
    "  std::string diagnostic = base::StringPrintf(\n      kSbDiagnosticUrl,\n      base::EscapeQueryParamValue(request_url().spec(), true).c_str());\n  GURL diagnostic_url(diagnostic);\n  diagnostic_url =\n      google_util::AppendGoogleLocaleParam(diagnostic_url, app_locale());\n  if (always_open_in_new_tab) {\n    controller()->OpenUrlInNewForegroundTab(diagnostic_url);\n  } else {\n    controller()->OpenURL(should_open_links_in_new_tab(), diagnostic_url);\n  }",
    "  // TMB: the Google diagnostic endpoint is removed, so there is nothing\n  // to open. An empty format string cannot be passed to\n  // base::StringPrintf.\n  return;",
    "// TMB: the Google diagnostic endpoint is removed",
    ""
  ],
  [
    "components/security_interstitials/core/safe_browsing_loud_error_ui.cc",
    "const char kReportPhishingErrorUrl[] =\n    \"https://safebrowsing.google.com/safebrowsing/report_error/?url=%s\";",
    "// Constants for the V4 phishing string upgrades. TMB removed the Google\n// report-error endpoint, so no URL remains here.",
    "// Constants for the V4 phishing string upgrades. TMB removed the Google",
    ""
  ],
  [
    "components/security_interstitials/core/safe_browsing_loud_error_ui.cc",
    "  std::string phishing_error = base::StringPrintf(\n      kReportPhishingErrorUrl,\n      base::EscapeQueryParamValue(request_url().spec(), true).c_str());\n  GURL phishing_error_url(phishing_error);\n  phishing_error_url =\n      google_util::AppendGoogleLocaleParam(phishing_error_url, app_locale());\n  if (always_open_in_new_tab) {\n    controller()->OpenUrlInNewForegroundTab(phishing_error_url);\n  } else {\n    controller()->OpenURL(should_open_links_in_new_tab(), phishing_error_url);\n  }",
    "  // TMB: the Google report-error endpoint is removed, so there is\n  // nothing to open. An empty format string cannot be passed to\n  // base::StringPrintf.\n  return;",
    "// TMB: the Google report-error endpoint is removed",
    ""
  ],
  [
    "chrome/browser/safe_browsing/download_protection/download_feedback.cc",
    "const char DownloadFeedback::kSbFeedbackURL[] =\n    \"https://safebrowsing.google.com/safebrowsing/uploads/chrome\";",
    "const char DownloadFeedback::kSbFeedbackURL[] = \"\";",
    "const char DownloadFeedback::kSbFeedbackURL[] = \"\";"
  ],
  [
    "chrome/browser/safe_browsing/download_protection/download_feedback.cc",
    "legacy_api_url: \"https://safebrowsing.google.com/safebrowsing/uploads/chrome\"",
    "legacy_api_url: \"\"",
    "legacy_api_url: \"\""
  ],
  [
    "chrome/browser/profile_resetter/reset_report_uploader.cc",
    "\"https://sb-ssl.google.com/safebrowsing/clientreport/chrome-reset\"",
    "\"\"",
    ""
  ],
  [
    "components/safe_browsing/core/browser/tailored_security_service/tailored_security_service.cc",
    "\"https://history.google.com/history/api/lookup?client=aesb\"",
    "\"\"",
    ""
  ],
  [
    "components/history/core/browser/web_history_service.cc",
    "\"https://history.google.com/history/api/lookup?client=chrome\"",
    "\"\"",
    ""
  ],
  [
    "components/history/core/browser/web_history_service.cc",
    "\"https://history.google.com/history/api/delete?client=chrome\"",
    "\"\"",
    ""
  ],
  [
    "components/history/core/browser/web_history_service.cc",
    "\"https://footprints-pa.googleapis.com/v1/read_chrome_history\"",
    "\"\"",
    ""
  ],
  [
    "components/history/core/browser/web_history_service.cc",
    "\"https://footprints-pa.googleapis.com/v1/delete_chrome_history\"",
    "\"\"",
    ""
  ],
  [
    "components/sync/base/sync_util.h",
    "\"https://clients4.google.com/chrome-sync\"",
    "\"\"",
    ""
  ],
  [
    "components/sync/base/sync_util.h",
    "\"https://clients4.google.com/chrome-sync/dev\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/new_tab_page/modules/file_suggestion/drive_service.cc",
    "\"https://appsitemsuggest-pa.googleapis.com/v1/items\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/spellchecker/spellcheck_hunspell_dictionary.cc",
    "\"https://redirector.gvt1.com/edgedl/chrome/dict/\"",
    "\"\"",
    ""
  ],
  [
    "components/network_time/network_time_tracker.cc",
    "constexpr char kTimeServiceURL[] = \"http://clients2.google.com/time/1/current\";",
    "constexpr char kTimeServiceURL[] = \"\";",
    ""
  ],
  [
    "components/translate/core/browser/translate_ranker_impl.cc",
    "#if BUILDFLAG(IS_ANDROID)\nconst char kDefaultTranslateRankerModelURL[] =\n    \"https://www.gstatic.com/chrome/intelligence/assist/ranker/models/\"\n    \"translate/android/translate_ranker_model_android_20170918.pb.bin\";",
    "#if BUILDFLAG(IS_ANDROID)\nconst char kDefaultTranslateRankerModelURL[] = \"\";",
    ""
  ],
  [
    "components/translate/core/browser/translate_ranker_impl.cc",
    "#elif defined(USE_AURA)\nconst char kDefaultTranslateRankerModelURL[] =\n    \"https://www.gstatic.com/chrome/intelligence/assist/ranker/models/\"\n    \"translate/2017/03/translate_ranker_model_20170329.pb.bin\";\n#else\nconst char kDefaultTranslateRankerModelURL[] =\n    \"https://www.gstatic.com/chrome/intelligence/assist/ranker/models/\"\n    \"translate/2017/03/translate_ranker_model_20170329.pb.bin\";\n#endif",
    "#elif defined(USE_AURA)\nconst char kDefaultTranslateRankerModelURL[] = \"\";\n#else\nconst char kDefaultTranslateRankerModelURL[] = \"\";\n#endif",
    ""
  ],
  [
    "components/translate/content/browser/contextual_translate_delegate.cc",
    "constexpr char kOnePlatformEndpoint[] =\n    \"https://translate-pa.googleapis.com/v1/translateHtml\";\nconstexpr char kOnePlatformEuEndpoint[] =\n    \"https://translate-pa.eu.rep.googleapis.com/v1/translateHtml\";\nconstexpr char kOnePlatformUsEndpoint[] =\n    \"https://translate-pa.us.rep.googleapis.com/v1/translateHtml\";",
    "constexpr char kOnePlatformEndpoint[] = \"\";\nconstexpr char kOnePlatformEuEndpoint[] = \"\";\nconstexpr char kOnePlatformUsEndpoint[] = \"\";",
    ""
  ],
  [
    "components/lens/lens_features.cc",
    "\"https://translate-pa.googleapis.com/v1/supportedLanguages\"",
    "\"\"",
    ""
  ],
  [
    "chrome/browser/media/webrtc/webrtc_event_log_uploader.h",
    "inline constexpr char kUploadURL[] = \"https://clients2.google.com/cr/report\";",
    "inline constexpr char kUploadURL[] = \"\";",
    ""
  ],
  [
    "chrome/browser/media/webrtc/webrtc_log_uploader.h",
    "static constexpr char kUploadURL[] = \"https://clients2.google.com/cr/report\";",
    "static constexpr char kUploadURL[] = \"\";",
    ""
  ],
  [
    "components/contextual_search/footprints/internal/fpop_service_impl.cc",
    "const char kFpopGetFacsUrl[] =\n    \"https://footprints-pa.googleapis.com/v1/get_facs\";\nconst char kFpopUpdateFacsUrl[] =\n    \"https://footprints-pa.googleapis.com/v1/update_activity_controls_settings\";\nconst char kFpopShouldShowMobileConsentFlowUrl[] =\n    \"https://footprints-pa.googleapis.com/\$rpc/\"\n    \"footprints.oneplatform.FootprintsService/ShouldShowMobileConsentFlow\";",
    "const char kFpopGetFacsUrl[] = \"\";\nconst char kFpopUpdateFacsUrl[] = \"\";\nconst char kFpopShouldShowMobileConsentFlowUrl[] = \"\";",
    ""
  ],
  [
    "components/history/core/browser/web_history_service.cc",
    "const char kOldQueryWebAndAppActivityUrl[] =\n    \"https://history.google.com/history/api/lookup?client=web_app\";\nconst char kNewQueryWebAndAppActivityUrl[] =\n    \"https://footprints-pa.googleapis.com/v1/get_facs\";",
    "const char kOldQueryWebAndAppActivityUrl[] = \"\";\nconst char kNewQueryWebAndAppActivityUrl[] = \"\";",
    ""
  ],
  [
    "components/enterprise/connectors/core/service_provider_config.cc",
    "constexpr ReportingConfig kGoogleReportingConfig = {\n    .url = \"https://chromereporting-pa.googleapis.com/v1/events\",\n};",
    "constexpr ReportingConfig kGoogleReportingConfig = {\n    .url = \"\",\n};",
    ""
  ],
  [
    "chrome/browser/ui/webui/autofill_and_password_manager_internals/internals_ui_handler.cc",
    "url::Origin::Create(GURL(\"https://content-autofill.googleapis.com\"))",
    "url::Origin::Create(GURL(\"\"))",
    ""
  ],
  [
    "chrome/browser/ui/webui/side_panel/read_anything/read_anything_untrusted_ui.cc",
    "      \"script-src 'self' chrome-untrusted://resources \"\n      \"chrome-untrusted://webui-test https://translate.googleapis.com \"\n      \"https://translate.google.com;\");",
    "      \"script-src 'self' chrome-untrusted://resources \"\n      \"chrome-untrusted://webui-test;\");",
    ""
  ],
  [
    "chrome/browser/ui/webui/side_panel/read_anything/read_anything_untrusted_ui.cc",
    "      \"connect-src 'self' https://translate.googleapis.com \"\n      \"https://translate.google.com;\");",
    "      \"connect-src 'self;\");",
    ""
  ],
  [
    "chrome/browser/ui/browser_ui_prefs.cc",
    "  registry->RegisterBooleanPref(\n      translate::prefs::kOfferTranslateEnabled, true,",
    "  registry->RegisterBooleanPref(\n      translate::prefs::kOfferTranslateEnabled, false,",
    ""
  ],
  [
    "components/translate/core/browser/translate_manager.cc",
    "bool TranslateManager::CanManuallyTranslate(bool menu_logging) {\n  return CanManuallyTranslateInternal(menu_logging,\n                                      /*is_partial_translate=*/false);\n}",
    "bool TranslateManager::CanManuallyTranslate(bool menu_logging) {\n  // TMB has no translation. Returning false here removes the right-click\n  // \"Translate to X\" item, the app-menu row and the omnibox page action,\n  // because browser_command_controller.cc:2207 gates all three on this.\n  return false;\n  return CanManuallyTranslateInternal(menu_logging,\n                                      /*is_partial_translate=*/false);\n}",
    "// TMB has no translation. Returning false here"
  ],
  [
    "components/translate/core/browser/translate_manager.cc",
    "bool TranslateManager::CanPartiallyTranslateTargetLanguage() {",
    "bool TranslateManager::CanPartiallyTranslateTargetLanguage() {\n  // TMB has no partial (selection) translate either.\n  return false;",
    "// TMB has no partial (selection) translate either.",
    ""
  ],
  [
    "components/translate/core/browser/translate_manager.cc",
    "  FilterForForcedTranslateLanguage(page_language_code, &decision,\n                                  translate_prefs);",
    "  // TMB: no translate offer, no auto-translate, no omnibox icon. This is\n  // the single choke point every one of those reads, and it is placed\n  // here rather than on the API-key check because the API key can be\n  // re-supplied through the GOOGLE_API_KEY environment variable.\n  decision.PreventAllTriggering();\n  return decision;\n\n  FilterForForcedTranslateLanguage(page_language_code, &decision,\n                                  translate_prefs);",
    "// TMB: no translate offer, no auto-translate, no omnibox icon.",
    ""
  ],
  [
    "chrome/browser/resources/settings/languages_page/translate_page.html.ts",
    "  <settings-toggle-button id=\"offerTranslateOtherLanguages\"\n      pref-key=\"translate.enabled\"",
    "  <!-- TMB does not translate. -->\n  <settings-toggle-button id=\"offerTranslateOtherLanguages\" ?hidden=\"true\"\n      pref-key=\"translate.enabled\"",
    "TMB does not translate."
  ],
  [
    "chrome/browser/resources/settings/languages_page/translate_page.html.ts",
    "<cr-collapse ?opened=\"\${!!this.translateEnabledPref_?.value}\">",
    "<cr-collapse ?hidden=\"true\" ?opened=\"\${!!this.translateEnabledPref_?.value}\">",
    ""
  ],
  [
    "chrome/browser/ui/webui/chrome_web_ui_configs.cc",
    "  map.AddWebUIConfig(std::make_unique<TranslateInternalsUIConfig>());\n",
    "",
    ""
  ],
  [
    "components/translate/core/common/translate_util.cc",
    "const char kSecurityOrigin[] = \"https://translate.googleapis.com/\";",
    "const char kSecurityOrigin[] = \"\";",
    ""
  ],
  [
    "components/translate/core/browser/translate_script.cc",
    "const char TranslateScript::kScriptURL[] =\n    \"https://translate.googleapis.com/translate_a/element.js\";",
    "const char TranslateScript::kScriptURL[] = \"\";",
    ""
  ],
  [
    "components/translate/core/browser/translate_language_list.cc",
    "constexpr std::string_view kLanguageListFetchPath =\n    \"translate_a/l?client=chrome\";",
    "constexpr std::string_view kLanguageListFetchPath = \"\";",
    ""
  ],
  [
    "chrome/browser/profiles/profiles_state.cc",
    "  registry->RegisterBooleanPref(prefs::kBrowserAddPersonEnabled, true);",
    "  registry->RegisterBooleanPref(prefs::kBrowserAddPersonEnabled, false);",
    ""
  ],
  [
    "chrome/browser/profiles/profiles_state.cc",
    "  registry->RegisterBooleanPref(prefs::kBrowserGuestModeEnabled, true);",
    "  registry->RegisterBooleanPref(prefs::kBrowserGuestModeEnabled, false);",
    ""
  ],
  [
    "chrome/browser/profiles/profiles_state.cc",
    "  registry->RegisterBooleanPref(prefs::kBrowserShowProfilePickerOnStartup,\n                                true);",
    "  registry->RegisterBooleanPref(prefs::kBrowserShowProfilePickerOnStartup,\n                                false);",
    ""
  ],
  [
    "chrome/browser/profiles/profiles_state.cc",
    "  registry->RegisterIntegerPref(\n      prefs::kBrowserProfilePickerAvailabilityOnStartup,\n      static_cast<int>(ProfilePicker::AvailabilityOnStartup::kEnabled));",
    "  registry->RegisterIntegerPref(\n      prefs::kBrowserProfilePickerAvailabilityOnStartup,\n      static_cast<int>(ProfilePicker::AvailabilityOnStartup::kDisabled));",
    ""
  ],
  [
    "components/signin/internal/identity_manager/primary_account_manager.cc",
    "  registry->RegisterBooleanPref(prefs::kSigninAllowed, true);",
    "  registry->RegisterBooleanPref(prefs::kSigninAllowed, false);",
    ""
  ],
  [
    "chrome/browser/ui/browser_command_controller.cc",
    "  command_updater_->UpdateCommandEnabled(IDC_SHOW_AVATAR_MENU,\n                                         /*state=*/normal_window);",
    "  command_updater_->UpdateCommandEnabled(IDC_SHOW_AVATAR_MENU,\n                                         /*state=*/profile()->IsIncognitoProfile());",
    ""
  ],
  [
    "chrome/browser/ui/toolbar/app_menu_model.cc",
    "#if !BUILDFLAG(IS_CHROMEOS)\n  sub_menus_.push_back(std::make_unique<ProfileSubMenuModel>(\n      this, browser()->GetProfile(),\n      BrowserWindow::FromBrowser(browser())->GetColorProvider()));\n  auto* const profile_submenu_model =\n      static_cast<ProfileSubMenuModel*>(sub_menus_.back().get());\n  AddSubMenu(kProfileMenuPlaceholder, profile_submenu_model->profile_name(),\n             profile_submenu_model);\n  SetIconForCommandId(kProfileMenuPlaceholder,\n                      profile_submenu_model->avatar_image_model());\n  SetElementIdentifierAt(GetIndexOfCommandId(kProfileMenuPlaceholder).value(),\n                         kProfileMenuItem);\n  SetAccessibleNameAt(GetIndexOfCommandId(kProfileMenuPlaceholder).value(),\n                      profile_submenu_model->accessible_name());\n  AddSeparator(ui::SPACING_SEPARATOR);\n#endif",
    "#if 0  // TMB has one profile. No submenu, no avatar, no switcher.\n  sub_menus_.push_back(std::make_unique<ProfileSubMenuModel>(\n      this, browser()->GetProfile(),\n      BrowserWindow::FromBrowser(browser())->GetColorProvider()));\n  auto* const profile_submenu_model =\n      static_cast<ProfileSubMenuModel*>(sub_menus_.back().get());\n  AddSubMenu(kProfileMenuPlaceholder, profile_submenu_model->profile_name(),\n             profile_submenu_model);\n  SetIconForCommandId(kProfileMenuPlaceholder,\n                      profile_submenu_model->avatar_image_model());\n  SetElementIdentifierAt(GetIndexOfCommandId(kProfileMenuPlaceholder).value(),\n                         kProfileMenuItem);\n  SetAccessibleNameAt(GetIndexOfCommandId(kProfileMenuPlaceholder).value(),\n                      profile_submenu_model->accessible_name());\n  AddSeparator(ui::SPACING_SEPARATOR);\n#endif",
    ""
  ],
  [
    "chrome/browser/resources/settings/settings_menu/settings_menu.html.ts",
    "      <a role=\"menuitem\" id=\"people\" href=\"/people\"\n          ?hidden=\"\${this.shouldHideMenuItem_(this.pageVisibility_?.people)}\"\n          class=\"cr-nav-menu-item\">",
    "      <!-- TMB hides people menu. -->\n      <a role=\"menuitem\" id=\"people\" href=\"/people\"\n          ?hidden=\"\${true}\"\n          class=\"cr-nav-menu-item\">",
    "TMB hides people menu."
  ],
  [
    "chrome/browser/resources/settings/people_page/people_page.html.ts",
    "        \@click=\"\${this.onSyncClick_}\"\n        role-description=\"\$i18n{subpageArrowRoleDescription}\"\n        ?hidden=\"\${this.shouldHideSyncSetupLinkRow_()}\">",
    "        \@click=\"\${this.onSyncClick_}\"\n        role-description=\"\$i18n{subpageArrowRoleDescription}\"\n        ?hidden=\"\${true}\">  <!-- TMB hides sync setup. -->",
    "TMB hides sync setup."
  ],
  [
    "chrome/browser/resources/settings/people_page/people_page.html.ts",
    "        \@click=\"\${this.onGoogleServicesClick_}\"\n        role-description=\"\$i18n{subpageArrowRoleDescription}\"\n        ?hidden=\"\${!this.shouldHideSyncSetupLinkRow_()}\">",
    "        \@click=\"\${this.onGoogleServicesClick_}\"\n        role-description=\"\$i18n{subpageArrowRoleDescription}\"\n        ?hidden=\"\${true}\">  <!-- TMB hides google services. -->",
    "TMB hides google services."
  ],
  [
    "chrome/browser/resources/settings/people_page/people_page.html.ts",
    "      <cr-link-row id=\"manage-google-account\" label=\"\$i18n{manageGoogleAccount}\"\n          ?hidden=\"\${!this.shouldShowGoogleAccount_}\"\n          \@click=\"\${this.onGoogleAccountClick_}\" external>",
    "      <cr-link-row id=\"manage-google-account\" label=\"\$i18n{manageGoogleAccount}\"\n          ?hidden=\"\${true}\"\n          \@click=\"\${this.onGoogleAccountClick_}\" external>  <!-- TMB hides manage google account. -->",
    "TMB hides manage google account."
  ],
  [
    "chrome/browser/resources/settings/people_page/people_page.html.ts",
    "      <cr-link-row id=\"edit-profile\" label=\"\$i18n{profileNameAndPicture}\"\n          \@click=\"\${this.onProfileClick_}\">",
    "      <!-- TMB has no profile editor. -->\n      <cr-link-row id=\"edit-profile\" label=\"\$i18n{profileNameAndPicture}\" hidden\n          \@click=\"\${this.onProfileClick_}\">",
    "TMB has no profile editor."
  ],
  [
    "content/browser/speech/network_speech_recognition_engine_impl.cc",
    "const char kWebServiceBaseUrl[] =\n    \"https://www.google.com/speech-api/full-duplex/v1\";",
    "const char kWebServiceBaseUrl[] = \"\";  // TMB: no cloud speech service.",
    ""
  ],
  [
    "services/device/geolocation/network_location_request.cc",
    "const char kNetworkLocationBaseUrl[] =\n    \"https://www.googleapis.com/geolocation/v1/geolocate\";",
    "const char kNetworkLocationBaseUrl[] = \"\";  // TMB: no Google geolocation.",
    ""
  ],
  [
    "components/password_manager/core/browser/generation/password_requirements_spec_fetcher_impl.cc",
    "GURL GetUrlForRequirementsSpec(int version, const std::string& hash_prefix) {\n  return GURL(base::StringPrintf(\n      \"https://www.gstatic.com/chrome/autofill/password_generation_specs/%d/%s\",\n      version, hash_prefix.c_str()));\n}",
    "// TMB: the spec file lives on gstatic.com, so there is no fetch and the\n// generator falls back to its default length.\nGURL GetUrlForRequirementsSpec(int version, const std::string& hash_prefix) {\n  return GURL();\n}",
    ""
  ],
  [
    "components/password_manager/core/browser/ui/passwords_grouper.cc",
    "constexpr char kDefaultFallbackIconUrl[] = \"https://t1.gstatic.com/faviconV2\";",
    "constexpr char kDefaultFallbackIconUrl[] = \"\";  // TMB: no gstatic favicon.",
    ""
  ],
  [
    "components/password_manager/core/browser/ui/passwords_grouper.cc",
    "constexpr char kDefaultAndroidIcon[] =\n    \"https://www.gstatic.com/images/branding/product/1x/play_apps_32dp.png\";",
    "constexpr char kDefaultAndroidIcon[] = \"\";  // TMB: no gstatic icon.",
    ""
  ],
  [
    "components/favicon/core/large_icon_service_impl.cc",
    "const char kGoogleServerV2Url[] = \"https://t0.gstatic.com/faviconV2\";",
    "const char kGoogleServerV2Url[] = \"\";  // TMB: no Google favicon server.",
    ""
  ],
  [
    "components/live_caption/google_api_translation_dispatcher.cc",
    "constexpr char kTranslateUrl[] =\n    \"https://translation.googleapis.com/language/translate/v2?key=%s\";",
    "// TMB disables the Live Translate network dispatcher below.",
    ""
  ],
  [
    "chrome/browser/ui/views/page_info/about_this_site_side_panel_coordinator.cc",
    "constexpr char kStaticLoadingScreenURL[] =\n    \"https://www.gstatic.com/diner/chrome/atp_loading.html\";",
    "constexpr char kStaticLoadingScreenURL[] = \"\";  // TMB: no gstatic screen.",
    ""
  ],
  [
    "chrome/browser/ui/views/page_info/merchant_trust_side_panel_coordinator.cc",
    "constexpr char kStaticLoadingScreenURL[] =\n    \"https://www.gstatic.com/diner/chrome/atp_loading.html\";",
    "constexpr char kStaticLoadingScreenURL[] = \"\";  // TMB: no gstatic screen.",
    ""
  ],
  [
    "chrome/browser/resources/side_panel/read_anything/app/read_anything_toolbar.ts",
    "  loadFontsStylesheet() {\n    const link = document.createElement('link');\n    link.rel = 'preload';\n    link.as = 'style';\n    link.href = 'https://fonts.googleapis.com/css?family=';\n    link.href += this.visualBrowserProxy_.getAllFonts().join('|');\n    link.href = link.href.replace(' ', '+');\n\n    link.addEventListener('load', () => {\n      link.media = 'all';\n      link.rel = 'stylesheet';\n      this.setFontsLoaded();\n    }, {once: true});\n\n    document.head.appendChild(link);\n  }",
    "  loadFontsStylesheet() {\n    // TMB: no Google Fonts. Reading Mode uses the fonts TMB ships, and\n    // the loaded signal is still delivered so the panel does not wait.\n    this.setFontsLoaded();\n  }",
    ""
  ],
  [
    "chrome/browser/resources/network_speech_synthesis/tts_extension.js",
    "  SPEECH_SERVER_URL_: 'https://www.google.com/speech-api/v2/synthesize?' +\n      'enc=mpeg&client=chromium',",
    "  SPEECH_SERVER_URL_: '',",
    ""
  ],
  [
    "chrome/browser/resources/network_speech_synthesis/mv3/tts_extension.js",
    "    this.SPEECH_SERVER_URL_ =\n        'https://www.google.com/speech-api/v2/synthesize?' +\n        'enc=mpeg&client=chromium';",
    "    this.SPEECH_SERVER_URL_ = '';",
    ""
  ],
  [
    "components/web_distiller/core/html/preview.html",
    "  <link href='https://fonts.googleapis.com/css?family=Roboto' rel='stylesheet' type='text/css'>\n",
    "  <!-- TMB: no Google Fonts; the page uses the fonts TMB ships. -->\n",
    ""
  ],
  [
    "components/web_distiller/core/html/web_distiller_viewer.html",
    "  <link href=\"https://fonts.googleapis.com/icon?family=Material+Icons\"\n      rel=\"stylesheet\">\n",
    "  <!-- TMB: no Google Fonts; the page uses the fonts TMB ships. -->\n",
    ""
  ],
  [
    "components/web_distiller/core/html/web_distiller_viewer.html",
    "  <link href=\"https://fonts.googleapis.com/css2?family=Lexend&family=Roboto&display=block\"\n      rel=\"stylesheet\" type=\"text/css\">\n",
    "",
    ""
  ]
];
TMB_SILENCE_EDITS
LIVE_TRANSLATE="$CHROMIUM_SRC/components/live_caption/google_api_translation_dispatcher.cc"
"$SCRIPT_DIR/silence_live_translate_tmb.sh" "$LIVE_TRANSLATE"
DOWNLOAD_PROTECTION="$CHROMIUM_SRC/chrome/browser/safe_browsing/download_protection/download_protection_delegate_desktop.cc"
"$SCRIPT_DIR/silence_download_protection_tmb.sh" "$DOWNLOAD_PROTECTION"
"$SCRIPT_DIR/silence_unverified_download_warning_tmb.sh" "$CHROMIUM_SRC"
"$SCRIPT_DIR/https_typed_navigation_tmb.sh" "$CHROMIUM_SRC"
MODEL_QUALITY_LOGS="$CHROMIUM_SRC/components/optimization_guide/core/model_quality/model_quality_logs_uploader_service.cc"
"$SCRIPT_DIR/silence_model_quality_logs_tmb.sh" "$MODEL_QUALITY_LOGS"
SAFE_SEARCH_STUB="$CHROMIUM_SRC/components/safe_search_api/stub_url_checker.cc"
"$SCRIPT_DIR/silence_safe_search_stub_tmb.sh" "$SAFE_SEARCH_STUB"
SILENCE_ROOTS=(chrome components content services extensions google_apis net ui third_party/blink)
SILENCE_TERMS='clients2.google.com/time|content-autofill.googleapis.com|www.gstatic.com/chrome/intelligence|sctauditing-pa.googleapis.com|clientreport/chrome-sct-auditing|sb-ssl.google.com/safebrowsing/clientreport|ohttp-relay-safebrowsing|optimizationguide-pa.googleapis.com/v1:Get|clients2.google.com/cr/|android.clients.google.com/checkin|android.clients.google.com/c2dm|passwordsleakcheck-pa.googleapis.com|versionhistory.googleapis.com|chromewebstore.googleapis.com/v2/items|chromereporting-pa.googleapis.com|webpermissionpredictions.googleapis.com|redirector.gvt1.com/edgedl/chrome/dict|translate.googleapis.com|translate-pa.googleapis.com|clients3.google.com|clients4.google.com/chrome-sync|history.google.com/history/api|footprints-pa.googleapis.com|tunnel-check.googlezip.net|tunnel.googlezip.net|dns.google/resolve|safesearch.googleapis.com|ckintersect-pa.googleapis.com|appsitemsuggest-pa.googleapis.com|aida.googleapis.com|chromemodelquality-pa.googleapis.com|scan.webprotect|clients2.google.com/domainreliability|www.google.com/speech-api|www.googleapis.com/geolocation/v1/geolocate|gstatic.com/chrome/autofill/password_generation_specs|t0.gstatic.com/faviconV2|t1.gstatic.com/faviconV2|play_apps_32dp.png|translation.googleapis.com/language/translate/v2|gstatic.com/diner/chrome/atp_loading|fonts.googleapis.com/css'
step_header "verify no Google endpoints"
if ! (cd "$CHROMIUM_SRC" && find "${SILENCE_ROOTS[@]}" \
  \( -type d \( -name ash -o -name chromeos -o -name chromecast -o -name ios -o -name out -o -name testing -o -name test -o -name tests -o -name unittest -o -name unittests -o -name browser_tests -o -name browsertest -o -name fuzzer -o -name fuzzers -o -name mock -o -name mocks -o -name benchmark -o -name benchmarks -o -name automated_tests -o -name test_support -o -name testonly -o -name tools -o -name examples -o -name uitest -o -name uitests -o -name web_tests -o -name manual_tests -o -name layout_tests -o -name perf_tests \) -prune \) -o \
  \( -type f \( -name '*.cc' -o -name '*.h' -o -name '*.mm' -o -name '*.hpp' -o -name '*.ts' -o -name '*.js' -o -name '*.mjs' -o -name '*.html' \) ! -name '*unittest*' ! -name '*browsertest*' ! -name '*fuzzertest*' ! -name '*uitest*' ! -name '*_test*' ! -name 'test_*' ! -name '*_mock*' ! -name 'mock_*' ! -name 'fake_*' -print0 \) | LC_ALL=C xargs -0 awk -v forbidden="$SILENCE_TERMS" -f "$SCRIPT_DIR/verify_silence_tmb.awk"); then
  die "silence: banned Google endpoint remains in production source"
fi
log "silence: no banned Google endpoint left in a non-test source file"
