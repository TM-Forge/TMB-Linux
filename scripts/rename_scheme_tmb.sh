#!/usr/bin/env bash
# Owner: Time And Time Studio
# Date: 2026-10-13 00:00 +0700

# Renames TMB's internal WebUI scheme from chrome:// to tmb://.
#
#   chrome://version   -> tmb://version
#   chrome://settings  -> tmb://settings
#   chrome://resources -> tmb://resources
#
# What does NOT change, and why:
#
#   chrome-untrusted://   a separate constant (kChromeUIUntrustedScheme). It is
#                         not a prefix of chrome://, so the bulk replacement
#                         below cannot reach it even by accident.
#   chrome-search://      same
#   chrome-error://       same
#   chrome-native://      same
#   chrome-extension://   extensions::kExtensionScheme. Renaming this would
#                         break every extension and the Web Store, and it is
#                         not the owner's ask.
#   devtools://           independent
#   about:                about:blank and about:srcdoc are special-cased before
#                         the rewrite and keep working untouched. about:version
#                         and friends keep working because the local copy of the
#                         scheme constant in components/url_formatter is renamed
#                         in lockstep below.
#   chromium://           not a WebUI scheme at all. It is the direct-launch /
#                         OS URL-handler scheme for Chromium-branded installs
#                         (chrome/install_static/chromium_install_modes.h:62).
#                         The owner's "chromium://" was the WebUI scheme, which
#                         in this tree is spelled chrome://.
#
# Why a script and not a handful of anchors: the scheme appears in roughly 1700
# production C++ files, 1600 WebUI frontend files, 39 .grd tables and a handful
# of .json allowlists. The constant itself is one line; the literals are the
# long tail, and missing any one of the first tier leaves a page blank rather
# than failing loudly. So: the constant and its clones are edited by anchor,
# everything else by a bulk replacement that is naturally idempotent.
#
# Everything here must land before the next build. Flipping the constant without
# the literals is worse than not flipping it at all: content/renderer/
# local_resource_url_loader_factory.cc:230 CHECKs the scheme on the first WebUI
# resource request, so a half-applied tree fails at startup instead of at
# compile time.
#
# Usage:
#   scripts/rename_scheme_tmb.sh [tmb-src-dir]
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
tma_ui_bootstrap 'TMA TOOL rename_scheme_tmb' "$REPO_ROOT" "$REPO_ROOT/App/TMB/rename_scheme_tmb.log" "$0" "$@"
tma_ui_begin 'TMA TOOL rename_scheme_tmb'
tma_plan_singleton "action-${BASHPID}-rename_scheme_tmb" 'TMA TOOL rename_scheme_tmb'

CHROMIUM_SRC="${1:-${TMB_SRC:-$HOME/chromium-tmb/src}}"
CHROMIUM_SRC="$(cd "$CHROMIUM_SRC" 2>/dev/null && pwd)" \
  || die "no TMB source tree at $CHROMIUM_SRC"
[[ -e "$CHROMIUM_SRC/.gn" ]] || die "no TMB source tree at $CHROMIUM_SRC"

# --- the constant, and every hard-coded clone of it ---------------------------
#
# There is no single definition of the WebUI scheme. //content owns the real
# one, and at least five other components carry a private copy because they
# deliberately do not depend on //content or //chrome. All six have to move
# together or the components disagree about what is a WebUI URL.
field_err "scheme" "tmb -- renaming the WebUI scheme chrome:// -> tmb://"
awk -v root="$CHROMIUM_SRC" -f "$SCRIPT_DIR/rename_scheme_edits_tmb.awk" <<'TMB_SCHEME_EDITS'
$constants = [
  [
    "content/public/common/url_constants.h",
    "inline constexpr char kChromeUIScheme[] = \"chrome\";  // Used for WebUIs.",
    "inline constexpr char kChromeUIScheme[] = \"tmb\";  // Used for WebUIs."
  ],
  [
    "components/url_formatter/url_fixer.cc",
    "const char kChromeUIScheme[] = \"chrome\";",
    "const char kChromeUIScheme[] = \"tmb\";"
  ],
  [
    "components/ukm/scheme_constants.cc",
    "const char kChromeUIScheme[] = \"chrome\";",
    "const char kChromeUIScheme[] = \"tmb\";"
  ],
  [
    "components/content_settings/core/browser/content_settings_utils.h",
    "const char kChromeUIScheme[] = \"chrome\";",
    "const char kChromeUIScheme[] = \"tmb\";"
  ],
  [
    "components/policy/core/browser/url_list/url_blocklist_manager.cc",
    "constexpr char kChromeScheme[] = \"chrome\"",
    "constexpr char kChromeScheme[] = \"tmb\""
  ],
  [
    "components/safe_browsing/core/browser/realtime/chrome_enterprise_url_lookup_service.cc",
    "inline constexpr char kChromeUIScheme[] = \"chrome\";",
    "inline constexpr char kChromeUIScheme[] = \"tmb\";"
  ],
  [
    "gpu/ipc/service/context_url.cc",
    "bool is_chrome = active_url.url().scheme() == \"chrome\";",
    "bool is_chrome = active_url.url().scheme() == \"tmb\";"
  ],
  [
    "components/safe_browsing/core/common/safe_browsing_prefs.cc",
    "(login_url.SchemeIsHTTPOrHTTPS() || login_url.SchemeIs(\"chrome\"))) {",
    "(login_url.SchemeIsHTTPOrHTTPS() || login_url.SchemeIs(\"tmb\"))) {"
  ],
  [
    "components/variations/net/variations_http_headers.cc",
    "request_initiator_url.SchemeIs(\"chrome\")) {",
    "request_initiator_url.SchemeIs(\"tmb\")) {"
  ],
  [
    "components/page_load_metrics/browser/metrics_web_contents_observer.cc",
    "!navigation_handle->GetURL().SchemeIs(\"chrome\")) {",
    "!navigation_handle->GetURL().SchemeIs(\"tmb\")) {"
  ],
  [
    "components/ukm/ukm_recorder_impl.cc",
    "if (url.SchemeIs(url::kAboutScheme) || url.SchemeIs(\"chrome\")) {",
    "if (url.SchemeIs(url::kAboutScheme) || url.SchemeIs(\"tmb\")) {"
  ],
  [
    "chrome/browser/lifetime/restartability_monitor.cc",
    "url.SchemeIs(\"chrome\") ||",
    "url.SchemeIs(\"tmb\") ||"
  ],
  [
    "chrome/browser/performance_manager/policies/discard_eligibility_policy.cc",
    "main_frame_url.SchemeIs(\"chrome\") ||",
    "main_frame_url.SchemeIs(\"tmb\") ||"
  ],
  [
    "third_party/blink/common/chrome_debug_urls.cc",
    "if (!(url.is_valid() && url.SchemeIs(\"chrome\") && url.DomainIs(\"crash\") &&",
    "if (!(url.is_valid() && url.SchemeIs(\"tmb\") && url.DomainIs(\"crash\") &&"
  ],
  [
    "third_party/blink/common/chrome_debug_urls.cc",
    "if (!url.SchemeIs(\"chrome\"))",
    "if (!url.SchemeIs(\"tmb\"))"
  ],
  [
    "third_party/blink/renderer/modules/accessibility/ax_object_cache_impl.cc",
    "internal_ui_checker_on_(GetDocument().Url().Protocol() == \"chrome\"),",
    "internal_ui_checker_on_(GetDocument().Url().Protocol() == \"tmb\"),"
  ],
  [
    "third_party/blink/renderer/platform/weborigin/security_origin.cc",
    "return protocol_ == \"chrome\" || protocol_ == \"chrome-untrusted\" ||",
    "return protocol_ == \"tmb\" || protocol_ == \"chrome-untrusted\" ||"
  ],
  [
    "chrome/browser/ui/views/global_media_controls/media_toolbar_button_contextual_menu.cc",
    "GURL(base::StrCat({\"chrome://\", chrome::kChromeUICastFeedbackHost})));",
    "GURL(base::StrCat({\"tmb://\", chrome::kChromeUICastFeedbackHost})));"
  ],
  [
    "mojo/public/tools/bindings/generators/mojom_ts_generator.py",
    "_CHROME_SCHEME_PREFIX = 'chrome:'\n_SHARED_MODULE_PREFIX = '//resources/mojo'\n\n\ndef _IsSharedModulePath(path):\n  return path.startswith(_SHARED_MODULE_PREFIX) or path.startswith(\n    _CHROME_SCHEME_PREFIX + _SHARED_MODULE_PREFIX\n  )\n\n\ndef _IsAbsoluteChromeResourcesPath(path):\n  return path.startswith('chrome://resources/') or path.startswith(\n    '//resources/'\n  )",
    "_CHROME_SCHEME_PREFIX = 'chrome:'\n# TMB ships kChromeUIScheme as \"tmb\", so a webui_module_path is spelled\n# tmb://resources/... Both spellings denote the same shared directory, and\n# the tests below have to accept both: falling back to a relative import\n# when the scheme is not recognised produces a module path TypeScript\n# cannot resolve.\n_WEBUI_SCHEME_PREFIXES = ('tmb:', 'chrome:')\n_SHARED_MODULE_PREFIX = '//resources/mojo'\n\n\ndef _StripWebUiScheme(path):\n  for prefix in _WEBUI_SCHEME_PREFIXES:\n    if path.startswith(prefix):\n      return path[len(prefix) :]\n  return path\n\n\ndef _IsSharedModulePath(path):\n  return path.startswith(_SHARED_MODULE_PREFIX) or any(\n    path.startswith(prefix + _SHARED_MODULE_PREFIX)\n    for prefix in _WEBUI_SCHEME_PREFIXES\n  )\n\n\ndef _IsAbsoluteChromeResourcesPath(path):\n  return path.startswith('//resources/') or any(\n    path.startswith(prefix + '//resources/')\n    for prefix in _WEBUI_SCHEME_PREFIXES\n  )",
    "_WEBUI_SCHEME_PREFIXES = ('tmb:', 'chrome:')"
  ],
  [
    "mojo/public/tools/bindings/generators/mojom_ts_generator.py",
    "          strip_prefix(\n            strip_prefix(import_full_path, _CHROME_SCHEME_PREFIX),\n            _SHARED_MODULE_PREFIX,\n          ),\n          strip_prefix(\n            strip_prefix(this_module_path, _CHROME_SCHEME_PREFIX),\n            _SHARED_MODULE_PREFIX,\n          ),",
    "          strip_prefix(\n            _StripWebUiScheme(import_full_path),\n            _SHARED_MODULE_PREFIX,\n          ),\n          strip_prefix(\n            _StripWebUiScheme(this_module_path),\n            _SHARED_MODULE_PREFIX,\n          ),"
  ],
  [
    "mojo/public/tools/bindings/generators/mojom_ts_generator.py",
    "      return strip_prefix(import_full_path, _CHROME_SCHEME_PREFIX)",
    "      return _StripWebUiScheme(import_full_path)"
  ],
  [
    "mojo/public/tools/bindings/generators/mojom_js_generator.py",
    "_CHROME_SCHEME_PREFIX = 'chrome:'\n_SHARED_MODULE_PREFIX = '//resources/mojo'\n\n\ndef _IsSharedModulePath(path):\n  return path.startswith(_SHARED_MODULE_PREFIX) or path.startswith(\n    _CHROME_SCHEME_PREFIX + _SHARED_MODULE_PREFIX\n  )\n\n\ndef _IsAbsoluteChromeResourcesPath(path):\n  return path.startswith('chrome://resources/') or path.startswith(\n    '//resources/'\n  )",
    "_CHROME_SCHEME_PREFIX = 'chrome:'\n# TMB ships kChromeUIScheme as \"tmb\", so a webui_module_path is spelled\n# tmb://resources/... Both spellings denote the same shared directory.\n_WEBUI_SCHEME_PREFIXES = ('tmb:', 'chrome:')\n_SHARED_MODULE_PREFIX = '//resources/mojo'\n\n\ndef _IsSharedModulePath(path):\n  return path.startswith(_SHARED_MODULE_PREFIX) or any(\n    path.startswith(prefix + _SHARED_MODULE_PREFIX)\n    for prefix in _WEBUI_SCHEME_PREFIXES\n  )\n\n\ndef _IsAbsoluteChromeResourcesPath(path):\n  return path.startswith('//resources/') or any(\n    path.startswith(prefix + '//resources/')\n    for prefix in _WEBUI_SCHEME_PREFIXES\n  )"
  ],
  [
    "tools/polymer/css_to_wrapper.py",
    "    if metadata['scheme'] in ['default', 'chrome']:\n      scheme = 'chrome:'",
    "    if metadata['scheme'] in ['default', 'chrome']:\n      scheme = 'tmb:'"
  ],
  [
    "tools/polymer/html_to_wrapper.py",
    "        'scheme': 'chrome:' if args.scheme == 'chrome' else '',",
    "        'scheme': 'tmb:' if args.scheme == 'chrome' else '',"
  ],
  [
    "tools/typescript/path_mappings.py",
    "      else 'chrome:'",
    "      else 'tmb:'"
  ],
  [
    "chrome/browser/resources/rewrite_imports.py",
    "    content = content.replace('//resources/', 'chrome://resources/')",
    "    content = content.replace('//resources/', 'tmb://resources/')"
  ],
  [
    "ui/webui/resources/tools/bundle_js.py",
    "  elif not (dep.startswith('chrome://') or dep.startswith('//')):",
    "  elif not (dep.startswith('tmb://') or dep.startswith('//')):"
  ],
  [
    "ui/webui/resources/tools/bundle_js.py",
    "    args.host_url = 'chrome://%s/' % args.host",
    "    args.host_url = 'tmb://%s/' % args.host"
  ]
];
TMB_SCHEME_EDITS

# --- the long tail: every chrome:// literal -----------------------------------
#
# Bulk, not anchored. The replacement is naturally idempotent -- once a file
# says tmb:// there is nothing left for sed to find -- and the file list is
# filtered to what this build actually compiles. ash/, chromeos/, chromecast/
# and ios/ are all behind an assert or a separate target graph, so a literal
# there is never seen by TMB and changing it would only create merge noise on
# the next Chromium bump.
field_err "scheme" "bulk -- chrome:// literals in the files this build links"
cd "$CHROMIUM_SRC"

# Directories whose contents are not in TMB's graph. ash/, chromeos/ and
# chromecast/ sit behind an assert(is_chromeos), ios/ is a separate target
# graph, and out/ is build output.
skip_dirs=(ash chromeos chromecast ios out third_party/devtools-frontend)

# find -prune predicates for the skip list. Each "-path X -prune -o" descends
# into everything else; the -o has to wrap the whole rest of the expression.
find_skip=()
for d in "${skip_dirs[@]}"; do
  find_skip+=( -path "*/$d/*" -prune -o )
done

# find -name predicates for the file types that can carry a scheme literal.
find_names=( \( -name '*.cc' -o -name '*.h' -o -name '*.mm' -o -name '*.hpp'
             -o -name '*.ts' -o -name '*.js' -o -name '*.mjs' -o -name '*.html'
             -o -name '*.css' -o -name '*.grd' -o -name '*.grdp' -o -name '*.json'
             -o -name '*.d.ts' -o -name '*.idl' -o -name '*.mojom' \) )

# Files whose basename or path says they are not part of the product.
find_not=( -not -path '*/test/*' -not -path '*/tests/*' -not -path '*/testing/*'
           -not -path '*/unittests/*' -not -path '*/browser_tests/*'
           -not -name '*unittest*' -not -name '*browsertest*' -not -name '*uitest*' )

count_hits() {
  # grep exits 1 when nothing matches, which under `set -o pipefail` would
  # abort the script on the very run where the rename is already complete.
  find . "${find_skip[@]}" -type f "${find_names[@]}" "${find_not[@]}" \
    -print0 2>/dev/null | xargs -0 grep -l 'chrome://' 2>/dev/null | wc -l \
    || true
}

before=$(count_hits)

# sed -i across the whole set. The replacement is idempotent: once a file says
# tmb:// there is nothing left for the pattern to match, so a second run of
# this script does no work.
find . "${find_skip[@]}" -type f "${find_names[@]}" "${find_not[@]}" \
  -print0 2>/dev/null | xargs -0 sed -i \
    -e 's|chrome://|tmb://|g' \
    -e 's|u"chrome://|u"tmb://|g' || true

after=$(count_hits)

# components/policy/resources/webui/test is shipped by the production policy
# WebUI target, so it must follow tmb:// despite living under test/.
policy_test_dir="$CHROMIUM_SRC/components/policy/resources/webui/test"
if [[ -d "$policy_test_dir" ]]; then
  find "$policy_test_dir" -type f \
    \( -name '*.ts' -o -name '*.css' -o -name '*.html' -o -name '*.js' \
       -o -name '*.mjs' -o -name '*.json' \) \
    -print0 2>/dev/null | xargs -0 -r sed -i 's|chrome://|tmb://|g' || true
fi

field_err "scheme" "files rewritten $before -> $((before - after))"

# --- the build's own view of the scheme ---------------------------------------
#
# A WebUI host is also named inside GN: bundle_js() takes an `external_paths`
# entry mapping chrome://<host>/ to a directory, and build_webui() takes a
# ts_path_mappings entry the same way. The source now imports tmb://<host>/..., so
# a mapping still keyed on chrome://<host>/ matches nothing and rollup fails with
# "Invalid absolute path: ... is not in |excludes| or |external_paths|".
#
# third_party is left alone on purpose: its .gni files name chrome://webui-test/
# and similar hosts for closure and for tests, none of which TMB compiles.
field_err "scheme" "gn -- host mappings in the files this build reads"
gn_skip=( -path '*/third_party/*' -prune -o -path '*/out/*' -prune -o
          -path '*/ash/*' -prune -o -path '*/chromeos/*' -prune -o
          -path '*/ios/*' -prune -o )
gn_names=( \( -name 'BUILD.gn' -o -name '*.gni' \) )
gn_not=( -not -path '*/test/*' -not -path '*/tests/*' -not -path '*/testing/*'
         -not -name '*_test.gni' )

gn_before=$(find . "${gn_skip[@]}" -type f "${gn_names[@]}" "${gn_not[@]}" \
  -print0 2>/dev/null | xargs -0 grep -l 'chrome://' 2>/dev/null | wc -l || true)

find . "${gn_skip[@]}" -type f "${gn_names[@]}" "${gn_not[@]}" \
  -print0 2>/dev/null | xargs -0 sed -i -e 's|chrome://|tmb://|g' || true

gn_after=$(find . "${gn_skip[@]}" -type f "${gn_names[@]}" "${gn_not[@]}" \
  -print0 2>/dev/null | xargs -0 grep -l 'chrome://' 2>/dev/null | wc -l || true)

field_err "scheme" "gn mappings rewritten $gn_before -> $gn_after"

# --- what must be gone, and what must still be there -------------------------
"$SCRIPT_DIR/verify_scheme_tmb.sh" "$CHROMIUM_SRC"

field_err "scheme" "tmb://version is the acceptance test once this is built"
