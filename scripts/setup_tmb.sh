#!/usr/bin/env bash
# Owner: Time And Time Studio
# Date: 2026-10-12 12:00 +0700

# Stands up a second Chromium checkout for TMB -- Time Mini Browser -- and
# brands it, leaving TMA's checkout alone.
#
# Why a second checkout and not a second out/ directory:
#
#   Branding a Chromium build means editing files in the source tree -- the
#   product name in chrome/app/theme/chromium/BRANDING, the string tables, the
#   User-Agent token, the updater and crash endpoints. Those edits are not GN
#   arguments, so they have no per-output-directory form: writing them into
#   $HOME/chromium/src would rename TMA to TMB as well, because both builds
#   read the same files. is_chrome_branded, the one GN switch for identity,
#   cannot be used instead -- it makes GN reach //chrome/browser/nearby_sharing/
#   internal/icons and two other directories that exist in this gclient but are
#   empty (checkout_src_internal is false), so gn gen fails outright.
#
#   Two checkouts is the only split that keeps the two programs independent:
#   TMA keeps a Chromium-branded tree, TMB gets a TMB-branded one, and neither
#   script can step on the other's source.
#
# When TMA's Chromium checkout exists, TMB copies it locally and drops TMA's
# graft. On a fresh machine, TMB fetches Chromium directly into its own checkout.
# Both routes pin and sync the tree before applying the TMB patches below.
# depot_tools is shared: it is tooling, not source, and two checkouts using one
# install is the normal arrangement.
#
# Idempotent. Re-running with the checkout in place skips the copy, re-verifies
# the tag, re-syncs, and re-applies branding (which reports each patch present).
#
# Usage:
#   scripts/setup_tmb.sh [tmb-src-dir] [source-checkout-dir]
#
# Environment:
#   TMB_SRC        destination src/.     Default: $HOME/chromium-tmb/src
#   CHROMIUM_SRC   checkout to copy from. Default: $HOME/chromium/src
#   DEPOT_TOOLS    depot_tools checkout.  Default: $HOME/depot_tools
#   CHROMIUM_TAG   override the pinned tag (otherwise read from CHROMIUM_VERSION)

set -euo pipefail

log() { tma_log "$@"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMA_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/tma_ui.sh"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
tma_ui_bootstrap 'TMA TOOL setup_tmb' "$REPO_ROOT" "$REPO_ROOT/App/TMB/setup_tmb.log" "$0" "$@"
tma_ui_begin 'TMA TOOL setup_tmb'
tma_plan_singleton "action-${BASHPID}-setup_tmb" 'TMA TOOL setup_tmb'

TMB_SRC="${1:-${TMB_SRC:-$HOME/chromium-tmb/src}}"
SRC_FROM="${2:-${CHROMIUM_SRC:-$HOME/chromium/src}}"
DEPOT_TOOLS="${DEPOT_TOOLS:-$HOME/depot_tools}"
TMB_PARENT="$(dirname "$TMB_SRC")"
SRC_PARENT="$(dirname "$SRC_FROM")"

# --- platform gate ------------------------------------------------------------
# Same gate as scripts/setup_chromium.sh: a checkout that can never be built is
# a several-hundred-gigabyte mistake, so it is caught before the copy.
case "$(uname -s)" in
  Linux) ;;
  *) die "TMB is Linux-only; this is $(uname -s)" ;;
esac

step_header "TMB checkout"
field_err "tmb src" "$TMB_SRC"

# --- depot_tools ---------------------------------------------------------------
# Shared with TMA's checkout. See the header: it is tooling, not source.
if [[ ! -d "$DEPOT_TOOLS" ]]; then
  log "Cloning depot_tools into $DEPOT_TOOLS"
  git clone https://chromium.googlesource.com/chromium/tools/depot_tools.git \
    "$DEPOT_TOOLS"
fi
export PATH="$DEPOT_TOOLS:$PATH"
command -v fetch >/dev/null || die "depot_tools is not on PATH"

CHROMIUM_TAG="${CHROMIUM_TAG:-$(tr -d '[:space:]' < "$TMA_ROOT/CHROMIUM_VERSION")}"
[[ -n "$CHROMIUM_TAG" ]] || die "CHROMIUM_VERSION is empty"

# --- the checkout --------------------------------------------------------------
if [[ -e "$TMB_SRC/.gn" ]]; then
  log "Checkout already present"
elif [[ -e "$SRC_FROM/.gn" ]]; then
  # Copy, excluding out/. TMA's out/Default is ~12 GB and TMB regenerates its
  # own; carrying it across would be paying to throw it away.
  log "Copying $SRC_FROM -> $TMB_SRC (excluding out/)"
  mkdir -p "$TMB_SRC"
  for f in "$SRC_FROM"/.* "$SRC_FROM"/*; do
    b="$(basename "$f")"
    case "$b" in .|..|out) continue ;; esac
    cp -a "$f" "$TMB_SRC/"
  done
  # .gclient and friends live one level above src/ and name the solution; a
  # checkout without them has no definition of what to sync.
  for f in .gclient .gclient_entries .gclient_previous_sync_commits \
           .gcs_entries .cipd; do
    [[ -e "$SRC_PARENT/$f" ]] && cp -a "$SRC_PARENT/$f" "$TMB_PARENT/"
  done
  [[ -e "$TMB_SRC/.gn" ]] || die "copy finished but $TMB_SRC/.gn is missing"

  # Strip TMA's graft, once, as part of the copy that brought it over.
  #
  # These are the wrong program's source: //tma is not built here, the root
  # BUILD.gn hook would resolve to a missing target, and the content_shell
  # patches target a binary TMB does not link. It has to be scoped to the copy:
  # `git checkout --force -- .` reverts the working tree, so running it on every
  # setup would undo scripts/brand_tmb.sh each time and make the brand step
  # report work it had already done.
  if [[ -d "$TMB_SRC/tma" || -e "$TMB_SRC/build/util/MINIBRANCH" ]]; then
    log "Removing TMA's graft (//tma is not built here)"
    rm -rf "$TMB_SRC/tma" "$TMB_SRC/build/util/MINIBRANCH"
    # --force over the four files scripts/setup_chromium.sh modifies: .gn, the
    # root BUILD.gn hook, content/shell/BUILD.gn and ui/base/ui_base_paths.cc.
    (cd "$TMB_SRC" && git checkout --force -- . >/dev/null 2>&1) ||
      log "warning: git checkout --force failed; the copied tree may be dirty"
  fi
else
  # A fresh machine has no TMA checkout to copy. Fetch Chromium into the TMB
  # parent directly so `./build.sh browser` is self-contained; the normal pin,
  # gclient sync, and TMB patch steps below then prepare this new source tree.
  log "No source checkout at $SRC_FROM; fetching Chromium into $TMB_PARENT"
  mkdir -p "$TMB_PARENT"
  (cd "$TMB_PARENT" && fetch --no-history chromium) ||
    die "fetch failed while creating $TMB_SRC"
  [[ -e "$TMB_SRC/.gn" ]] || die "fetch finished but $TMB_SRC/.gn is missing"
fi

# --- pin to the released tag ---------------------------------------------------
# A pin that moves the tree drops uncommitted edits, branding included, which is
# why scripts/brand_tmb.sh runs after this rather than before it.
at="$(git -C "$TMB_SRC" describe --tags --exact-match 2>/dev/null || true)"
if [[ "$at" != "$CHROMIUM_TAG" ]]; then
  if [[ -n "$at" ]]; then
    log "Pinning Chromium $at -> $CHROMIUM_TAG"
  else
    log "Pinning Chromium $(git -C "$TMB_SRC" rev-parse --short HEAD 2>/dev/null || echo unknown) -> $CHROMIUM_TAG"
  fi
  git -C "$TMB_SRC" fetch --no-tags --depth=1 origin \
    "refs/tags/$CHROMIUM_TAG:refs/tags/$CHROMIUM_TAG" ||
    die "no such Chromium tag: $CHROMIUM_TAG"
  git -C "$TMB_SRC" checkout --force --detach "refs/tags/$CHROMIUM_TAG"
else
  log "Chromium already at $CHROMIUM_TAG"
fi

field_err "pinned" "$(git -C "$TMB_SRC" describe --tags --always 2>/dev/null || echo unknown)"

# --- deps for exactly that revision --------------------------------------------
# Copied deps match the copied revision, so this normally reports nothing to do.
# It runs anyway: it is the step that proves the copy is complete, and it is
# idempotent. --jobs=4 keeps parallel fetches under googlesource's 429 quota.
log "gclient sync --no-history --jobs=4"
sync_status=0
(cd "$TMB_PARENT" && tma_retry 3 60 'gclient sync' gclient sync --no-history --jobs=4) || sync_status=$?
case $sync_status in
  0) ;;
  129|130|131|143) exit "$sync_status" ;;
  *) die "gclient sync failed after 3 attempts" ;;
esac

# --- TMB source patches --------------------------------------------------------
# This block runs after either a local copy or a fresh fetch, and after pinning
# and gclient sync. Keep every source edit in these idempotent command scripts:
# a clean checkout must receive exactly the same TMB changes as an existing one.
# Re-running setup reapplies anything a new pin or checkout reset removed.
#
# Branding identifies the product and clears endpoints that have no GN switch.
step_header "brand"
"$SCRIPT_DIR/brand_tmb.sh" "$TMB_SRC"
node "$SCRIPT_DIR/disable_external_extensions_tmb.cjs" "$TMB_SRC"

# --- silence -------------------------------------------------------------------
# Branding says who TMB is; this step applies TMB runtime-behaviour patches. It
# clears outbound Google endpoints and disables Translate and multi-profile.
# It also applies the Safe Browsing download-check and model-quality uploader
# startup fixes through silence_tmb.sh helper scripts. All edits are idempotent
# and are reapplied after a fresh clone, pin, or gclient sync.
step_header "silence"
"$SCRIPT_DIR/silence_tmb.sh" "$TMB_SRC"

# --- scheme --------------------------------------------------------------------
# The WebUI scheme follows the product name: chrome:// becomes tmb://. The
# constant, its five hard-coded clones, and every chrome:// literal in a file
# this build links move together, because flipping the constant alone leaves a
# tree that CHECKs at startup rather than failing at compile time.
step_header "scheme"
"$SCRIPT_DIR/rename_scheme_tmb.sh" "$TMB_SRC"

# --- icons ---------------------------------------------------------------------
# Regenerated from the TMB SVG assets rather than patched, because the PNGs
# are a pure function of the source artwork; the script only writes when a
# rendered icon differs from what is already on disk.
step_header "icons"
"$SCRIPT_DIR/icons_tmb.sh" "$TMB_SRC"
step_header "TMB About page and dark theme"
"$SCRIPT_DIR/brand_about_tmb.sh" "$TMB_SRC"
step_header "TMB UI cleanup and crash prevention"
"$SCRIPT_DIR/prune_ui_tmb.sh" "$TMB_SRC"

step_header "TMB minimal browser and local privacy"
"$SCRIPT_DIR/minimal_tmb.sh" "$TMB_SRC"

# Apply the remaining source patches during setup (browser new) only.
node "$SCRIPT_DIR/deny_notifications_tmb.cjs" "$TMB_SRC"
node "$SCRIPT_DIR/mailto_notice_tmb.cjs" "$TMB_SRC"
node "$SCRIPT_DIR/reload_only_tmb.cjs" "$TMB_SRC"
node "$SCRIPT_DIR/disable_desktop_handoffs_tmb.cjs" "$TMB_SRC"
node "$SCRIPT_DIR/patch-tmb-source.cjs" screenCapture "$TMB_SRC"
node "$SCRIPT_DIR/remove_redirect_loop_google_link_tmb.cjs" "$TMB_SRC"
node "$SCRIPT_DIR/remove_google_ui_links_tmb.cjs" "$TMB_SRC"
node "$SCRIPT_DIR/disable_web_app_install_shortcuts_tmb.cjs" "$TMB_SRC"
node "$SCRIPT_DIR/fix_omnibox_hover_tmb.cjs" "$TMB_SRC"
node "$SCRIPT_DIR/patch-tmb-source.cjs" downloads "$TMB_SRC"
"$SCRIPT_DIR/silence_unverified_download_warning_tmb.sh" "$TMB_SRC"
node "$SCRIPT_DIR/block_extension_installs_tmb.cjs" "$TMB_SRC"
"$SCRIPT_DIR/https_typed_navigation_tmb.sh" "$TMB_SRC"

step_header "TMB local Widevine preparation"
"$SCRIPT_DIR/setup_widevine_tmb.sh" "$TMB_SRC"

step_header "ready"
field "source" "$TMB_SRC"
field "pinned" "$(git -C "$TMB_SRC" describe --tags --always 2>/dev/null || echo unknown)"
field "next" "./build.sh browser"
