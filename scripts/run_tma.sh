#!/usr/bin/env bash
# Owner: Time And Time Studio
# Date: 2026-10-09 08:50 +0700

# Runs the TMA display shell on a Wayland session.
#
# Usage:
#   scripts/run_tma.sh
#
# TMA takes no arguments at all. Its name, its Wayland app_id and window floor
# are locked in //tma/BUILD.gn at build time, which is what makes two runs of
# the same binary do the same thing. There is no locked startup URL.
#
# Environment:
#   CHROMIUM_SRC  Chromium src/ directory. Default: $HOME/chromium/src
#   TMA_OUT       GN output directory.     Default: <chromium-src>/out/Default

set -euo pipefail

log() { tma_log_err "$@"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$SCRIPT_DIR/tma_ui.sh"

CHROMIUM_SRC="${CHROMIUM_SRC:-$HOME/chromium/src}"
TMA_OUT="${TMA_OUT:-$CHROMIUM_SRC/out/Default}"

EXE="$TMA_OUT/tmb"
[[ -x "$EXE" ]] || die "$EXE not found; run scripts/build_tma.sh first"

# TMA is built with ozone_auto_platforms=false / ozone_platform="wayland", so
# there is no X11 or headless fallback: without a Wayland connection the
# process cannot open a window at all.
if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
  die "WAYLAND_DISPLAY is not set. TMA only supports Wayland; start it from a Wayland session (e.g. GNOME on Wayland, KDE Plasma Wayland, sway, Hyprland)."
fi

exec "$EXE"
