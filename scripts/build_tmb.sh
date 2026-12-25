#!/usr/bin/env bash
# Owner: Time And Time Studio
# Date: 2026-10-12 12:00 +0700

# Builds TMB -- Time Mini Browser -- the full //chrome browser, as opposed to
# the content_shell-based display shell that scripts/build_tma.sh builds.
#
# TMB has its own Chromium checkout ($HOME/chromium-tmb/src, see
# scripts/setup_tmb.sh) because branding is a source edit and source edits are
# not per-output-directory. Within that checkout the build still gets its own GN
# output directory:
#
#   <tma-src>/out/Default   //tma:tma          scripts/build_tma.sh
#   <tmb-src>/out/TMB       //chrome:chrome    this script
#
# Separate directories mean separate args.gn, so neither build can reconfigure
# the other. //chrome cannot be pointed at out/Default anyway: TMA's arg sweep
# was tuned against a content_shell graph, and full Chrome pulls asserts that
# sweep never had to satisfy.
#
# What TMB turns off, and why it is an argument rather than a patch:
#
#   Google sign-in and profile sync   google_apis/BUILD.gn:87 only emits
#                                     GOOGLE_API_KEY / _CLIENT_ID / _CLIENT_SECRET
#                                     when the three args are non-empty. With them
#                                     at their default "", HasOAuthClientConfigured()
#                                     is false, CanEnableDiceForBuild() returns
#                                     false (account_consistency_mode_manager.cc:
#                                     63), and AccountConsistencyMethod pins to
#                                     kDisabled. Leaving the keys unset is the
#                                     whole switch -- there is no
#                                     enable_browser_signin arg in this tree.
#   On-device AI / ML                 use_on_device_model_service, enable_constraints,
#                                     build_with_internal_optimization_guide and
#                                     the TFLite/LiteRT backends. Glic, which is
#                                     Gemini in Chrome, is already DISABLED by
#                                     default on Linux (chrome/common/chrome_features
#                                     .cc:529).
#
# Two AI-ish args look turnable and are not: enable_compose is assert()ed at
# chrome/browser/compose/BUILD.gn:8 and reached unconditionally from
# chrome/browser/renderer_context_menu/BUILD.gn:122; build_with_model_execution
# is assert()ed at chrome/browser/ai/BUILD.gn:7. Both stay at default true.
# chrome/browser/ai and chrome/browser/glic are compiled in either way -- their
# deps at chrome/browser/BUILD.gn:928/960/2057/2135 are unconditional -- so what
# these args buy is the feature being off, not the code being absent.
#
# Usage:
#   scripts/build_tmb.sh [--no-build] [--jobs N] [tmb-src-dir] [output-dir]
#                        [target]
#
#   --no-build     write args.gn and stop; no ninja
#   --jobs N       ninja parallelism. Default: the core count, or TMB_JOBS
#
# Environment:
#   TMB_SRC        TMB's Chromium src/ directory. Default: $HOME/chromium-tmb/src
#   TMB_OUT        GN output directory.          Default: <tmb-src>/out/TMB
#   DEPOT_TOOLS    depot_tools checkout.          Default: $HOME/depot_tools
#   TMB_TARGET     ninja target.                  Default: chrome
#   TMB_JOBS       ninja parallelism.             Default: the core count
#
# On jobs: the default is the core count, and it is passed to ninja explicitly
# rather than left to ninja's own guess, so the number is visible in the log
# line instead of having to be inferred. That count is optimistic for this
# build: every compilation is thin LTO, and each clang spawns threads on top of
# the job count, so twelve jobs here have driven the load average to nineteen
# on thirty gigabytes of RAM and crashed the frontend on a large generated
# file. If the build dies with a clang segfault rather than an error message,
# the number is too high -- bring it down with --jobs or TMB_JOBS rather than
# retrying.

set -euo pipefail

log() { tma_log "$@"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

no_build=0
jobs="${TMB_JOBS:-$(nproc)}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-build) no_build=1; shift ;;
    --jobs)     [[ $# -ge 2 ]] || die "--jobs needs a number"
                jobs="$2"; shift 2 ;;
    --jobs=*)   jobs="${1#--jobs=}"; shift ;;
    *)          break ;;
  esac
done
[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || die "--jobs must be a positive integer, got '$jobs'"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMA_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

source "$SCRIPT_DIR/tma_ui.sh"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
tma_ui_bootstrap 'TMA TOOL build_tmb' "$REPO_ROOT" "$REPO_ROOT/App/TMB/build_tmb.log" "$0" "$@"
tma_ui_begin 'TMA TOOL build_tmb'
tma_plan_singleton "action-${BASHPID}-build_tmb" 'TMA TOOL build_tmb'

CHROMIUM_SRC="${1:-${TMB_SRC:-$HOME/chromium-tmb/src}}"
TMB_OUT="${2:-${TMB_OUT:-$CHROMIUM_SRC/out/TMB}}"
TMB_TARGET="${TMB_TARGET:-${3:-chrome}}"
DEPOT_TOOLS="${DEPOT_TOOLS:-$HOME/depot_tools}"

[[ -e "$CHROMIUM_SRC/.gn" ]] || die "no TMB source tree at $CHROMIUM_SRC; run ./build.sh new first"

# gn comes from depot_tools' shim, which resolves buildtools/linux64/gn
# relative to the solution directory -- so it has to run from inside src/.
export PATH="$DEPOT_TOOLS:$PATH"

# Source patching and CDM preparation belong to `./build.sh new`. Regenerate the
# product and tab-favicon PNGs on every build, though: those source assets may
# change independently, and Chromium's resource compiler consumes the PNGs.
log "Refreshing TMB product icons and white tab favicon"
"$SCRIPT_DIR/icons_tmb.sh" "$CHROMIUM_SRC"
node "$SCRIPT_DIR/tmb_newtab_favicon.cjs" "$CHROMIUM_SRC"
node "$SCRIPT_DIR/mailto_notice_tmb.cjs" "$CHROMIUM_SRC"
node "$SCRIPT_DIR/reload_only_tmb.cjs" "$CHROMIUM_SRC"
node "$SCRIPT_DIR/disable_desktop_handoffs_tmb.cjs" "$CHROMIUM_SRC"
node "$SCRIPT_DIR/patch-tmb-source.cjs" screenCapture "$CHROMIUM_SRC"
node "$SCRIPT_DIR/remove_redirect_loop_google_link_tmb.cjs" "$CHROMIUM_SRC"
node "$SCRIPT_DIR/remove_google_ui_links_tmb.cjs" "$CHROMIUM_SRC"
node "$SCRIPT_DIR/patch-tmb-source.cjs" downloads "$CHROMIUM_SRC"
# Keep schemeless address-bar input on https:// for every incremental build.
node "$SCRIPT_DIR/patch-tmb-source.cjs" https "$CHROMIUM_SRC"
node "$SCRIPT_DIR/block_extension_installs_tmb.cjs" "$CHROMIUM_SRC"
# Keep .pak resources uncompressed so UI/startup never pays gzip/brotli decode.
"$SCRIPT_DIR/uncompressed_resources_tmb.sh" "$CHROMIUM_SRC"
# Refresh compiled-in site adapters on incremental builds as well.
"$SCRIPT_DIR/content_shields_tmb.sh" "$CHROMIUM_SRC"
"$SCRIPT_DIR/controls_scrollbars_tmb.sh" "$CHROMIUM_SRC"
"$SCRIPT_DIR/remove_devtools_tmb.sh" "$CHROMIUM_SRC"
"$SCRIPT_DIR/tab_modal_position_tmb.sh" "$CHROMIUM_SRC"
"$SCRIPT_DIR/app_menu_block_tmb.sh" "$CHROMIUM_SRC"
"$SCRIPT_DIR/omnibox_icons_tmb.sh" "$CHROMIUM_SRC"

# --- GN arguments -------------------------------------------------------------
# Deliberately short. TMA's 292-line args.gn sweeps every argument that defaults
# to true out of a content_shell graph; most of that sweep is tuned against
# targets full Chrome still needs, and copying it here would mean rediscovering
# the traps twice. Everything below is either a platform constraint, a feature
# TMB turns off by requirement, or a trim verified against this graph.
GN_ARGS=$(cat <<'EOF'
# --- where the build runs ----------------------------------------------------
# Every step compiles on this machine; no remote cache is contacted.
use_remoteexec = false

# ninja, not siso. //build/toolchain/siso.gni declares the arg only so it can
# live here, and nothing acts on it while use_remoteexec is false.
use_siso = false

# --- build type ---------------------------------------------------------------
is_debug = false
symbol_level = 0
blink_symbol_level = 0
# CI speed: skip Chromium's clang analysis plugins and stack auto-init.
clang_use_chrome_plugins = false
clang_use_raw_ptr_plugin = false
clang_use_unsafe_buffers_plugin = false
init_stack_vars = false
treat_warnings_as_errors = false
# Startup speed: no DCHECK/AllocToken instrumentation in the shipped browser.
dcheck_always_on = false
v8_dcheck_always_on = false
enable_expensive_dchecks = false
partition_alloc_dcheck_always_on = false
use_alloc_token = false
# Favor runtime speed over smaller binaries; WebUI/code cache helps startup.
optimize_for_size = false
v8_force_optimize_speed = true
optimize_webui = true
enable_webui_generate_code_cache = true
v8_use_external_startup_data = true
use_v8_context_snapshot = true
include_both_v8_snapshots = false
# Official release optimization: PGO + ThinLTO + profile-guided code layout.
is_official_build = true
use_thin_lto = true
chrome_pgo_phase = 2
enable_call_graph_profile_sort = true
is_cfi = false
use_cfi_icall = false
enable_extensions = true
enable_extensions_core = true
enable_printing = false
enable_print_preview = false
enable_basic_print_dialog = false
use_cups = false

# --- platform: Wayland only ---------------------------------------------------
# ozone_auto_platforms=false keeps ozone_platform_x11 out of the graph along
# with //ui/x11; ozone_platform names the one backend that is built.
ozone_auto_platforms = false
ozone_platform = "wayland"
ozone_platform_wayland = true

# Chromium carries its own static FFmpeg with Chrome branding, so H.264/AAC
# support is embedded in the browser and never comes from a system package.
media_use_ffmpeg = true
proprietary_codecs = true
ffmpeg_branding = "Chrome"

# Make Linux VA-API probing explicit for this Wayland/x86_64 build. Chromium
# uses the bundled AMD-only libva/Mesa runtime staged into the app bundle.
use_vaapi = true

# --- toolkit: Views only, no GTK and no GIO -----------------------------------
# use_gtk is false, which keeps //ui/gtk out of the graph entirely -- full
# Chrome on Linux does not require the GTK toolkit and this build shows no GTK
# widget.
#
# The interesting one is use_gio. ui::GSettingsNew is the desktop-settings
# reader: it is what //net uses to pick up the system proxy, and what
# device_signals uses to read the lock-screen state. Every call site is
# already inside `#if defined(USE_GIO)` -- net/proxy_resolution/
# proxy_config_service_linux.cc:42,242,1247 and
# components/device_signals/core/common/linux/platform_utils_linux.cc -- and
# the macro itself comes from //build/linux:gio_config, which //net
# (net/BUILD.gn:1989) and device_signals (BUILD.gn:64) attach only while
# use_gio is true.
#
# So the three flags line up cleanly and nothing is patched:
#
#   use_gio = false  the GSettings call sites are not compiled, and neither is
#                    ui/base/glib/gsettings.cc -- the call and its definition
#                    disappear together. Linking is clean.
#   use_glib = false //ui/base/glib leaves the graph (ui/base/BUILD.gn:576),
#                    which also drops use_atk (build/config/ui.gni:42) and
#                    with it atk, atk-bridge-2.0 and their headers.
#   use_gtk  = false //ui/gtk is not built at all.
#
# Setting use_glib false *without* use_gio false is what broke the first
# build: the macro stayed defined for //net while the code that defines the
# symbol stopped being compiled, so the binary compiled completely and then
# failed at link with nothing left to resolve it:
#
#   ld.lld: error: undefined symbol: ui::GSettingsNew(char const*)
#
# The proxy system is therefore gone by construction rather than removed: TMB
# never reads the desktop's proxy settings, there is no gsettings client to
# link, and the proxy is whatever the user sets in TMB itself.
use_gtk = false
use_glib = false
use_gio = false

# WebRTC's portal screencast is off independently: it is a feature TMB does not
# expose, and it would add a pipewire dependency for nothing.
rtc_use_pipewire = false

# --- Google sign-in and profile sync: off -------------------------------------
# The three google_apis args are left at their default "" -- that is the switch.
# See the header of this script.
enable_bound_session_credentials = false
enable_device_bound_sessions = false
enable_offline_pages = false
enable_rlz = false

# --- on-device AI: off ---------------------------------------------------------
# Glic (Gemini in Chrome) is already DISABLED by default on Linux, so this is
# the rest of the on-device stack rather than the assistant itself.
use_on_device_model_service = false
enable_constraints = false
enable_ml_internal = false
build_with_internal_optimization_guide = false
enable_webui_contextual_tasks_composebox = false
webnn_use_litert = false
build_tflite_with_xnnpack = false
build_litert_with_xnnpack = false

# --- nothing dials out ---------------------------------------------------------
# TMB is meant to be a standalone browser: it does not report, does not update,
# does not fetch anything, and does not probe. Some of this is already the
# default for a non-Chrome-branded build and is listed here only so the reason
# is visible in one place; the rest is switched off explicitly.
#
# Already off, needing no line below:
#   enable_updater              is_chrome_branded && ... -> false
#                               (chrome/browser/buildflags.gni:16). Chromium
#                               has no auto-updater at all -- the Omaha client
#                               is compiled only for Chrome-branded builds.
#   enable_update_notifications is_chrome_branded -> false
#   report_activity             is_chrome_branded -> false
#   enable_rlz                  is_chrome_branded && ... -> false, and
#                               impossible on Linux anyway
#   enable_request_header_integrity  is_chrome_branded -> false
#   google_api_key, google_default_client_id, google_default_client_secret
#                               all default to "", which is the switch
#   crash minidump upload       empty URL for non-branded builds
#                               (components/crash/core/app/crash_reporter_client.cc:25)
#   UMA/UKM upload              components/metrics/server_urls.grd ships every
#                               server URL as "-" -- blank -- for Chromium
#
# Could not be turned off here, and emptied in scripts/brand_tmb.sh instead:
#   Safe Browsing            safe_browsing_mode = 0 makes //chrome/test's
#                            targets reference components that no longer exist,
#                            so gn gen fails with unresolved dependencies
#   captive portal detection enable_captive_portal_detection = false removes
#                            //chrome/browser/captive_portal:captive_portal,
#                            which //chrome/browser:core still needs
#   Variations / Finch       no switch removes the seed fetch
#   component updater        no switch removes it, and it is what pulls Screen
#                            AI and the translate packs
#   domain reliability       no switch, and the baked-in configs are compiled
#                            into a .cc by bake_in_configs.py
# Each of those keeps its code but has its URL constants emptied, so the
# requests fail to form rather than going anywhere.

# Switched off here, each of which would otherwise dial something:
enable_reporting = false
#   The Reporting API and Network Error Reporting. Endpoints come from the site
#   rather than from Google, but the uploader is gone either way.
enable_library_cdms = true
support_cdm_server_certificate = true
enable_widevine = true
bundle_widevine_cdm = true
enable_cdm_host_verification = false
#   Widevine is bundled locally; DRM license requests are initiated by websites.
structured_metrics_enabled = false
structured_metrics_debug_enabled = false
#   Structured metrics have no upload endpoint in a Chromium build, but there is
#   no reason to collect them either.

# mDNS / service discovery are deliberately left on: they are LAN-only multicast
# (224.0.0.251:5353, SSDP/UPnP), never Google, and
# chrome/browser/local_discovery/BUILD.gn:7 asserts on enable_service_discovery
# so turning it off is not available on this target.

# --- not needed ----------------------------------------------------------------
enable_remoting = false
enable_chromoting_crashpad = false
devtools_bundle = false
EOF
)

mkdir -p "$TMB_OUT"

# Disable the UBSan hardening cflags while keeping the config targets defined:
# some third-party BUILD.gn files (wuffs) explicitly remove one of these configs.
SANITIZERS_GNI="$CHROMIUM_SRC/build/config/sanitizers/sanitizers.gni"
if [[ -f "$SANITIZERS_GNI" ]]; then
  if grep -Fq '_condition = !is_ubsan && !is_wasm && is_clang' "$SANITIZERS_GNI"; then
    sed -i 's/_condition = !is_ubsan && !is_wasm && is_clang/_condition = false \&\& !is_ubsan \&\& !is_wasm \&\& is_clang/' "$SANITIZERS_GNI"
  fi
fi

# PGO (official build) needs the matching Linux browser profile and V8
# builtins profile before GN can generate the build.
export PATH="$DEPOT_TOOLS:$PATH"
log "Ensuring Chromium PGO profile and V8 builtins profile"
TMB_PGO_TXT="$CHROMIUM_SRC/chrome/build/linux.pgo.txt"
TMB_PGO_NAME="$(tr -d '[:space:]' < "$TMB_PGO_TXT")"
if [[ ! -s "$CHROMIUM_SRC/chrome/build/pgo_profiles/$TMB_PGO_NAME" ]]; then
  python3 "$CHROMIUM_SRC/tools/update_pgo_profiles.py" \
    --target=linux update \
    --gs-url-base=chromium-optimization-profiles/pgo_profiles
fi
python3 "$CHROMIUM_SRC/v8/tools/builtins-pgo/download_profiles.py" \
  download --depot-tools "$CHROMIUM_SRC/third_party/depot_tools" \
  --check-v8-revision --quiet

field_err "gn gen" "$TMB_OUT"
(cd "$CHROMIUM_SRC" && tma_tool gn gen "$TMB_OUT" --args="$GN_ARGS")

if [[ "$no_build" == 1 ]]; then
  field_err "args.gn" "$TMB_OUT/args.gn"
  exit 0
fi

# Choose a Ninja binary that can read this output directory's build log. The
# bundled version writes v6; distro Ninja 1.13+ reads v7. Never let Ninja
# discard a newer log and silently schedule the whole browser again.
NINJA_LOG_VERSION=""
if [[ -f "$TMB_OUT/.ninja_log" ]]; then
  NINJA_LOG_VERSION="$(sed -n '1s/^# ninja log v//p' "$TMB_OUT/.ninja_log")"
fi
if [[ -n "${TMB_NINJA:-}" ]]; then
  NINJA="$TMB_NINJA"
else
  BUNDLED_NINJA="$CHROMIUM_SRC/third_party/ninja/ninja"
  case "$NINJA_LOG_VERSION" in
    ""|6)
      NINJA="$BUNDLED_NINJA"
      ;;
    7)
      SYSTEM_NINJA="$(PATH=/usr/local/bin:/usr/bin:/bin command -v ninja || true)"
      [[ -n "$SYSTEM_NINJA" && -x "$SYSTEM_NINJA" ]] ||
        die ".ninja_log is v7; install Ninja 1.13+ or set TMB_NINJA"
      SYSTEM_NINJA_VERSION="$("$SYSTEM_NINJA" --version)"
      MINIMUM_NINJA_VERSION="$(printf '%s\n' 1.13.0 "$SYSTEM_NINJA_VERSION" | sort -V | head -n 1)"
      [[ "$MINIMUM_NINJA_VERSION" == "1.13.0" ]] ||
        die ".ninja_log is v7; Ninja $SYSTEM_NINJA_VERSION cannot read it"
      NINJA="$SYSTEM_NINJA"
      ;;
    *)
      die "Unsupported .ninja_log version '$NINJA_LOG_VERSION'; set TMB_NINJA explicitly"
      ;;
  esac
fi
[[ -x "$NINJA" ]] || die "$NINJA not found; run ./build.sh new first"

log "ninja -C $TMB_OUT -j $jobs $TMB_TARGET (log v$NINJA_LOG_VERSION, $NINJA)"
tma_tool "$NINJA" -C "$TMB_OUT" -j "$jobs" "$TMB_TARGET"
field "built" "$TMB_OUT/$TMB_TARGET"
