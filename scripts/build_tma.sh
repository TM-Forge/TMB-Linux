#!/usr/bin/env bash
# Owner: Time And Time Studio
# Date: 2026-10-09 08:50 +0700

# Builds the TMA display shell.
#
# Usage:
#   scripts/build_tma.sh [--jobs N] [chromium-src-dir] [output-dir]
#
#   --jobs N       ninja parallelism. Default: the core count, or TMA_JOBS
#
# Environment:
#   CHROMIUM_SRC  Chromium src/ directory. Default: $HOME/chromium/src
#   TMA_OUT       GN output directory.     Default: <chromium-src>/out/Default
#   TMA_JOBS      ninja parallelism.       Default: the core count
#
# On jobs: this is the same knob scripts/build_tmb.sh has, with the same
# default. See the comment beside the ninja invocation below.

set -euo pipefail

log() { tma_log "$@"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$SCRIPT_DIR/tma_conf.sh"
source "$SCRIPT_DIR/tma_ui.sh"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
tma_ui_bootstrap 'TMA TOOL build_tma' "$REPO_ROOT" "$REPO_ROOT/App/TMB/build_tma.log" "$0" "$@"
tma_ui_begin 'TMA TOOL build_tma'
tma_plan_singleton "action-${BASHPID}-build_tma" 'TMA TOOL build_tma'

jobs="${TMA_JOBS:-$(nproc)}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --jobs)   [[ $# -ge 2 ]] || die "--jobs needs a number"
              jobs="$2"; shift 2 ;;
    --jobs=*) jobs="${1#--jobs=}"; shift ;;
    *)        break ;;
  esac
done
[[ "$jobs" =~ ^[1-9][0-9]*$ ]] || die "--jobs must be a positive integer, got '$jobs'"

CHROMIUM_SRC="${1:-${CHROMIUM_SRC:-$HOME/chromium/src}}"
TMA_OUT="${2:-${TMA_OUT:-$CHROMIUM_SRC/out/Default}}"

[[ -e "$CHROMIUM_SRC/.gn" ]] || die "no Chromium source tree at $CHROMIUM_SRC"
[[ -f "$CHROMIUM_SRC/tma/BUILD.gn" ]] || die "TMA not grafted onto the checkout; run scripts/setup_chromium.sh first"
[[ -d "$TMA_OUT" ]] || die "no build directory at $TMA_OUT; run scripts/setup_chromium.sh first"

# tmb.conf is baked into args.gn by setup_chromium.sh, so an edit to the file
# only takes effect on the next setup. Catching the difference here is cheaper
# than compiling a binary that opens the wrong URL and finding out at runtime.
conf_app="$(tma_conf_name)"
conf_startup="$(tma_conf_get startup)" || conf_startup=""
built_app="$(sed -nE 's/^tma_app_name = "(.*)"$/\1/p' "$TMA_OUT/args.gn" 2>/dev/null | tail -n1)"
if [[ -n "$built_app" && "$built_app" != "$conf_app" ]]; then
  die "tmb.conf app_name is '$conf_app' but this build was configured with '$built_app'; run scripts/setup_chromium.sh first"
fi
if grep -q '^tma_startup_url = ' "$TMA_OUT/args.gn" 2>/dev/null; then
  built_url="$(sed -nE 's/^tma_startup_url = "(.*)"$/\1/p' "$TMA_OUT/args.gn" | tail -n1)"
  built_startup="url:$built_url"
  if [[ "$built_startup" != "$conf_startup" ]]; then
    die "tmb.conf startup is '$conf_startup' but this build was configured with '$built_startup'; run scripts/setup_chromium.sh first"
  fi
fi

# ninja only ever adds outputs, so a <app_name>_resources directory left by an
# older build would sit there forever. There is no packaged page any more, so
# drop any copy rather than ship one nobody can open.
stale="$TMA_OUT/${conf_app}_resources"
if [[ -d "$stale" ]]; then
  log "Removing $stale (TMA has no packaged page any more)"
  rm -rf "$stale"
fi

# ninja itself, not autoninja. autoninja exists to choose between siso, ninja
# and reclient by reading args.gn, and to compute -j; the choice is pinned by
# `use_siso = false` (see scripts/setup_chromium.sh) and remote exec is off.
# That leaves one Python process standing between this script and the build
# for nothing. -j is still passed explicitly, and for the reason
# scripts/build_tmb.sh passes it: ninja's own guess is invisible in the log,
# whereas an explicit number can be read off the line, argued with, and
# changed with --jobs or TMA_JOBS when the machine is under load.
#
# The binary ships in the checkout rather than in depot_tools, so it is named
# by path and this script needs neither depot_tools on PATH nor a `command -v`
# probe to find it.
NINJA="$CHROMIUM_SRC/third_party/ninja/ninja"
[[ -x "$NINJA" ]] || die "$NINJA not found; run scripts/setup_chromium.sh first"

log "ninja -C $TMA_OUT -j $jobs tma"
tma_tool "$NINJA" -C "$TMA_OUT" -j "$jobs" tma

field "built" "$TMA_OUT/$conf_app"
tma_artifact "$TMA_OUT/$conf_app"
