#!/usr/bin/env bash
# Owner: Time And Time Studio
# Date: 2026-10-09 08:50 +0700

# TMB — Time Mini Browser.
#
#   ./build.sh            incremental build and package an existing TMB checkout
#   ./build.sh new        first-run deps + setup, then build and package TMB
#   ./build.sh deps       install Fedora packages only
#   ./build.sh setup      fetch/pin Chromium + TMB patches + gn gen only
#   ./build.sh build      incremental build of //chrome:chrome only
#   ./build.sh package    stage and archive the built TMB browser
#   ./build.sh run        launch the staged TMB browser (Wayland only)
#   ./build.sh clean      drop out/TMB and staged files, keep the checkout
#   ./build.sh distclean  drop the TMB checkout and staged files as well
#
# The first run is heavy (Chromium source + toolchains + a full compile).
# After that every step is idempotent: re-running only rebuilds what changed.
#
# Environment (all optional):
#   TMB_SRC         TMB Chromium src/ directory. Default: $HOME/chromium-tmb/src
#   TMB_OUT         GN output directory.          Default: <tmb-src>/out/TMB
#   DEPOT_TOOLS     depot_tools checkout.          Default: $HOME/depot_tools
#   CHROMIUM_TAG    Override the tag pinned in CHROMIUM_VERSION
#   TMB_JOBS        ninja parallelism.             Default: the core count
#
# One flag, accepted on either side of the subcommand:
#
#   ./build.sh --jobs 8
#   ./build.sh new --jobs 8
#   ./build.sh --jobs=8 new

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

source "$SCRIPT_DIR/scripts/tma_conf.sh"
source "$SCRIPT_DIR/scripts/tma_ui.sh"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
TMOS_CLI_SUDO_POLICY=none
# Only `deps` and first-run `new` need sudo; incremental `./build.sh` stays
# unprivileged when the build dependencies are already present.
_sudo_scan=1
_sudo_action_seen=1
while (( _sudo_scan <= $# )); do
  _sudo_arg=${!_sudo_scan}
  case $_sudo_arg in
    --jobs) _sudo_scan=$((_sudo_scan + 2)); continue ;;
    --jobs=*) _sudo_scan=$((_sudo_scan + 1)); continue ;;
    deps|new) TMOS_CLI_SUDO_POLICY=required; _sudo_action_seen=1; break ;;
    build|setup|run|package|clean|distclean) _sudo_action_seen=1; break ;;
    *) TMOS_CLI_SUDO_POLICY=required; _sudo_action_seen=1; break ;;
  esac
done
if ((_sudo_action_seen == 0)); then TMOS_CLI_SUDO_POLICY=required; fi
export TMOS_CLI_SUDO_POLICY
tma_ui_bootstrap 'TMB BUILD' "$REPO_ROOT" "$SCRIPT_DIR/build.log" "$0" "$@"
tma_ui_begin 'TMB BUILD'

# Register the known top-level work before it starts so the parent percentage
# has a stable denominator. Detail stays nested under the TMA BUILD heading.
TMA_STEP_IDS=()
TMA_STEP_INDEX=0
register_step() {
  local id="tma-step-${BASHPID}-${#TMA_STEP_IDS[@]}"
  TMA_STEP_IDS+=("$id")
  if [[ ${TMOS_CLI_PLAN_LOCKED:-} == 1 ]]; then
    tma_stage_register "$id" "$1"
  else
    tma_plan_register "$id" "$1"
  fi
}
step() {
  local label=$* id=${TMA_STEP_IDS[TMA_STEP_INDEX]:-}
  [[ -n $id ]] || { printf 'error: step is missing from the locked plan: %s\n' "$label" >&2; return 2; }
  TMA_STEP_INDEX=$((TMA_STEP_INDEX + 1))
  if [[ ${TMOS_CLI_PLAN_OWNED:-} == 1 ]]; then tma_plan_start "$id" "$label";
  else tma_stage_start "$id" "$label"; fi
  rule '-'
  printf '  %s\n' "$label"
  rule '-'
}
finish_step() { tma_plan_done "${TMA_STEP_IDS[TMA_STEP_INDEX-1]}"; }

# Where the build lands.  Kept in sync with TMB_OUT / TMB_SRC below.
out_dir() { printf '%s' "${TMB_OUT:-${TMB_SRC:-$HOME/chromium-tmb/src}/out/TMB}"; }

# Where the staged, stripped copy lands.
stage_dir() { printf '%s' "${TMOS_APP_WORK_ROOT:-$SCRIPT_DIR/../../work/apps}/TMB/browser"; }

report() {
  local out pkg app exe
  out="$(out_dir)"
  pkg="$(stage_dir)"
  app="$(tma_conf_name)"
  exe="$out/$app"

  printf '\n'
  rule '='
  printf '  TMA build report\n'
  rule '='

  if [[ ! -x "$exe" ]]; then
    printf '\n  expected %s but it is missing\n' "$exe"
    rule '='
    return 1
  fi

  printf '\n'
  field "binary" "$exe"
  field "size" "$(du -h --apparent-size "$exe" | cut -f1)"
  printf '\n'
  field "packaged" "$pkg"
  if [[ -x "$pkg/$app" ]]; then
    printf '    %-17s %s (stripped)\n' "$app" "$(du -h --apparent-size "$pkg/$app" | cut -f1)"
    printf '    %-17s %s\n' "content_shell.pak" "$(du -h --apparent-size "$pkg/content_shell.pak" | cut -f1)"
    printf '    %-17s %s\n' "total" "$(du -sh --apparent-size "$pkg" | cut -f1)"
  fi

  printf '\n'
  rule '-'
  if [[ -x "$pkg/$app" ]]; then
    printf '  %-14s %q\n' "run it with" "$pkg/$app"
  else
    printf '  %-14s %q\n' "run it with" "$exe"
  fi
  field "ship it with" "$pkg"
  if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
    printf '\n  note: no WAYLAND_DISPLAY here; start TMA from a Wayland session\n'
  fi
  rule '='
}

# --jobs belongs to the build scripts underneath, not to any one subcommand, so
# it is lifted out here rather than handled in the case below. That is what
# makes `./build.sh --jobs 8` and `./build.sh build --jobs 8` the same call:
# everything left in "$@" after this loop is the subcommand and whatever that
# subcommand itself takes -- an output directory for package, for instance.
jobs_args=()
pos_args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --jobs)   if (($# < 2)); then
                printf 'error: --jobs needs a number\n' >&2
                exit 2
              fi
              jobs_args+=("--jobs" "$2")
              shift 2
              ;;
    --jobs=*) jobs_args+=("$1"); shift ;;
    *)        pos_args+=("$1"); shift ;;
  esac
done
set -- ${pos_args[@]+"${pos_args[@]}"}

case "${1:-}" in
  ''|new)
    if [[ "${1:-}" == new ]]; then
      register_step 'first-run deps'
      register_step 'first-run setup (clone, sync, patch)'
    fi
    register_step 'browser build'
    if [[ " ${pos_args[*]} " != *" --no-build "* ]]; then
      register_step 'package browser'
      register_step 'archive browser'
    fi
    ;;
  deps) register_step 'deps' ;;
  setup) register_step 'setup' ;;
  build) register_step 'build' ;;
  run) register_step 'run TMB';;
  package) register_step 'package' ;;
  clean) register_step 'remove build outputs' ;;
  distclean) register_step 'remove Chromium checkout and build output' ;;
esac
tma_plan_lock

case "${1:-}" in
  ''|new)
    if [[ "${1:-}" == "new" ]]; then
      shift
      step "first-run deps"
      scripts/install_deps.sh
      finish_step
      step "first-run setup (clone, sync, patch)"
      # setup_tmb reapplies minimal_tmb_extra.sh (including tab Pin/Unpin and favicon patches).
      scripts/setup_tmb.sh
      finish_step
    fi
    step "browser build"
    scripts/build_tmb.sh "$@" ${jobs_args[@]+"${jobs_args[@]}"}
    finish_step
    if [[ " ${pos_args[*]} " != *" --no-build "* ]]; then
      step "package browser"
      rm -rf -- "$(stage_dir)" "$TMOS_APP_WORK_ROOT/TMB/browser"
      mkdir -p "$(stage_dir)"
      package_args=()
      [[ $# -ge 1 ]] && package_args+=("$1")
      [[ $# -ge 2 ]] && package_args+=("$2")
      scripts/package_tmb.sh "${package_args[@]}"
      finish_step
      step "archive browser"
      ./pack.sh browser
      finish_step
    fi
    ;;
  deps)
    shift
    step "deps"
    scripts/install_deps.sh "$@"
    finish_step
    ;;
  setup)
    shift
    step "setup"
    scripts/setup_tmb.sh "$@"
    finish_step
    ;;
  build)
    shift
    step "build"
    scripts/build_tmb.sh "$@" ${jobs_args[@]+"${jobs_args[@]}"}
    finish_step
    ;;
  run)
    step "run TMB"
    run_dir="$(stage_dir)"
    [[ -x "$run_dir/tmb" ]] || { printf 'error: %s/tmb not found; run ./build.sh first\n' "$run_dir" >&2; exit 1; }
    "$run_dir/tmb" "$@"
    finish_step
    ;;
  package)
    shift
    step "package"
    package_args=()
    [[ $# -ge 1 ]] && package_args+=("$1")
    [[ $# -ge 2 ]] && package_args+=("$2")
    scripts/package_tmb.sh "${package_args[@]}"
    ./pack.sh browser
    finish_step
    ;;
  clean)
    step "remove build outputs"
    rm -rf "$(out_dir)" "$(stage_dir)"
    finish_step
    ;;
  distclean)
    step "remove Chromium checkout and build output"
    rm -rf "${TMB_SRC:-$HOME/chromium-tmb/src}" "$(stage_dir)"
    finish_step
    ;;
  *)
    printf 'usage: %s [--jobs N] [new|deps|setup|build|run|package|clean|distclean]\n' "$0" >&2
    exit 2
    ;;
esac
