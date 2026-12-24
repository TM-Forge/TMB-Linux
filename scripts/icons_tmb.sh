#!/usr/bin/env bash
# Owner: Time And Time Studio
# Date: 2026-10-12 12:00 +0700

# Regenerates every product icon in the TMB checkout from one SVG.
#
# Why this script exists at all: Chromium's resource pipeline has no SVG
# rasterizer. tools/grit/grit/gather/ ships ten gatherers and none of them can
# read SVG; the product SVG only reaches the build through a BINDATA include
# (chrome/app/theme/chrome_unscaled_resources.grd:87), which copies bytes
# verbatim. Everything else is PNG, and the scale-aware path -- chrome_scaled_
# image.py:66 -- asserts the PNG magic before it will touch a file, so pointing
# a .grd entry at an SVG fails at build time rather than at load. The PNGs
# therefore have to exist before the build starts, which is what this script
# produces.
#
# The rasterizer is librsvg through rsvg-convert, installed by
# scripts/install_deps.sh. It renders at the requested canvas dimensions while
# respecting the TMB mark SVG's viewBox and preserveAspectRatio attributes. This
# avoids depending on Python GI bindings or a Python image library.
# The output PNGs match the requested dimensions without resampling a master image.
#
# Idempotency: each file is rendered and compared byte-for-byte against what
# is already on disk, and only rewritten on a difference. Re-running the
# script does not touch the tree, so ninja does not re-run grit and the
# repack steps. Editing the source SVGs is what invalidates them.
#
# What is covered, and what is deliberately not:
#
#   every square product mark   root, linux, default_{100,200}_percent,
#                               components/resources; tab favicon uses its
#                               dedicated white TMB mark
#   the two source SVGs         chromium/product_logo.svg and
#                               chromium/product_logo_animation.svg, which are
#                               what the BINDATA include reads
#   wordmark-shaped files       97x22, 171x32, 194x44, 342x64 -- these carry
#                               the "Chromium" logotype today. There is no text
#                               to put there, so the mark is rendered at
#                               min(width, height) and centred; the canvas
#                               dimensions the .grd expects are preserved
#   _white wordmark variants    generated from the orange product mark. The
#                               dedicated white source is reserved for the tab
#                               favicon shown on TMB's orange active tab.
#   win/*.ico, mac/**,          not in a Linux build: .rc and .icns are never
#   chromeos/**, product_logo_22_mono  read by this target
#   webstore_icon*,             replaced like everything else -- the request
#   favicon_password_manager      was every icon, and these are square
#
# Usage:
#   scripts/icons_tmb.sh [tmb-src-dir]
#
# Environment:
#   TMB_SRC      TMB's Chromium src/ directory. Default: $HOME/chromium-tmb/src
#   TMB_ICON_SVG source artwork.             Default: <repo>/assets/tmb/icons/tmb-mark.svg
#   TMB_FAVICON_SVG white tab favicon artwork. Default: <repo>/assets/tmb/icons/tmb-favicon.svg

set -euo pipefail

log() { tma_log "$@"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMA_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/tma_ui.sh"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
tma_ui_bootstrap 'TMA TOOL icons_tmb' "$REPO_ROOT" "$REPO_ROOT/App/TMB/icons_tmb.log" "$0" "$@"
tma_ui_begin 'TMA TOOL icons_tmb'
tma_plan_singleton "action-${BASHPID}-icons_tmb" 'TMA TOOL icons_tmb'

CHROMIUM_SRC="${1:-${TMB_SRC:-$HOME/chromium-tmb/src}}"
ICON_SVG="${TMB_ICON_SVG:-$TMA_ROOT/assets/tmb/icons/tmb-mark.svg}"
FAVICON_SVG="${TMB_FAVICON_SVG:-$TMA_ROOT/assets/tmb/icons/tmb-favicon.svg}"

[[ -e "$CHROMIUM_SRC/.gn" ]] || die "no TMB source tree at $CHROMIUM_SRC; run scripts/setup_tmb.sh first"
[[ -f "$ICON_SVG" ]] || die "no source artwork at $ICON_SVG"
[[ -f "$FAVICON_SVG" ]] || die "no tab favicon artwork at $FAVICON_SVG"


command -v rsvg-convert >/dev/null 2>&1 || die "rsvg-convert is missing; install librsvg2-tools"

# Each entry is path|width|height. rsvg-convert writes to the requested
# canvas while preserving the source SVG's aspect ratio and transparency.
TARGETS=(
  "chrome/app/theme/chromium/product_logo_16.png|16|16"
  "chrome/app/theme/chromium/product_logo_24.png|24|24"
  "chrome/app/theme/chromium/product_logo_48.png|48|48"
  "chrome/app/theme/chromium/product_logo_64.png|64|64"
  "chrome/app/theme/chromium/product_logo_128.png|128|128"
  "chrome/app/theme/chromium/product_logo_256.png|256|256"
  "chrome/app/theme/chromium/linux/product_logo_24.png|24|24"
  "chrome/app/theme/chromium/linux/product_logo_48.png|48|48"
  "chrome/app/theme/chromium/linux/product_logo_64.png|64|64"
  "chrome/app/theme/chromium/linux/product_logo_128.png|128|128"
  "chrome/app/theme/chromium/linux/product_logo_256.png|256|256"
  "chrome/app/theme/default_100_percent/chromium/linux/product_logo_16.png|16|16"
  "chrome/app/theme/default_100_percent/chromium/linux/product_logo_32.png|32|32"
  "chrome/app/theme/default_100_percent/chromium/product_logo_16.png|16|16"
  "chrome/app/theme/default_100_percent/chromium/product_logo_32.png|32|32"
  "chrome/app/theme/default_200_percent/chromium/product_logo_16.png|32|32"
  "chrome/app/theme/default_200_percent/chromium/product_logo_32.png|64|64"
  "chrome/app/theme/default_100_percent/chromium/favicon_password_manager.png|16|16"
  "chrome/app/theme/default_200_percent/chromium/favicon_password_manager.png|32|32"
  "chrome/app/theme/default_100_percent/chromium/webstore_icon.png|256|256"
  "chrome/app/theme/default_100_percent/chromium/webstore_icon_16.png|16|16"
  "chrome/app/theme/default_100_percent/chromium/webstore_icon_32.png|32|32"
  "chrome/app/theme/default_200_percent/chromium/webstore_icon.png|512|512"
  "chrome/app/theme/default_200_percent/chromium/webstore_icon_16.png|32|32"
  "chrome/app/theme/default_200_percent/chromium/webstore_icon_32.png|64|64"
  "chrome/app/theme/default_100_percent/chromium/product_logo_name_22.png|97|22"
  "chrome/app/theme/default_200_percent/chromium/product_logo_name_22.png|194|44"
  "chrome/app/theme/default_100_percent/chromium/product_logo_name_22_white.png|97|22"
  "chrome/app/theme/default_200_percent/chromium/product_logo_name_22_white.png|194|44"
  "components/resources/default_100_percent/chromium/product_logo.png|171|32"
  "components/resources/default_200_percent/chromium/product_logo.png|342|64"
  "components/resources/default_100_percent/chromium/product_logo_white.png|171|32"
  "components/resources/default_200_percent/chromium/product_logo_white.png|342|64"
)

rewritten=0
unchanged=0
missing=0
for spec in "${TARGETS[@]}"; do
  IFS='|' read -r rel width height <<< "$spec"
  dest="$CHROMIUM_SRC/$rel"
  if [[ ! -f "$dest" ]]; then
    ((missing+=1))
    continue
  fi
  tmp="$(mktemp --suffix=.png)"
  if ! rsvg-convert --width "$width" --height "$height" "$ICON_SVG" > "$tmp"; then
    rm -f "$tmp"
    die "could not render $rel"
  fi
  if cmp -s "$tmp" "$dest"; then
    ((unchanged+=1))
    rm -f "$tmp"
  else
    cp "$tmp" "$dest"
    rm -f "$tmp"
    ((rewritten+=1))
    log "wrote $rel (${width}x${height})"
  fi
done

# Chromium uses favicon_product for internal pages such as New tab. Keep that
# compact mark white so it remains visible on TMB's orange active-tab theme;
# other browser and desktop product icons continue to use the orange source.
for spec in \
  "components/resources/default_100_percent/chromium/favicon_product.png|16|16" \
  "components/resources/default_200_percent/chromium/favicon_product.png|32|32"; do
  IFS='|' read -r rel width height <<< "$spec"
  dest="$CHROMIUM_SRC/$rel"
  if [[ ! -f "$dest" ]]; then
    ((missing+=1))
    continue
  fi
  tmp="$(mktemp --suffix=.png)"
  if ! rsvg-convert --width "$width" --height "$height" "$FAVICON_SVG" > "$tmp"; then
    rm -f "$tmp"
    die "could not render $rel"
  fi
  if cmp -s "$tmp" "$dest"; then
    ((unchanged+=1))
    rm -f "$tmp"
  else
    cp "$tmp" "$dest"
    rm -f "$tmp"
    ((rewritten+=1))
    log "wrote $rel (${width}x${height}, white TMB favicon)"
  fi
done

# New tab's browser-tab icon is a separate theme resource from favicon_product.
# Keep the white TMB artwork in both actual scale assets consumed by GRIT.
for spec in \
  "chrome/app/theme/default_100_percent/common/favicon_ntp.png|16|16" \
  "chrome/app/theme/default_200_percent/common/favicon_ntp.png|32|32"; do
  IFS='|' read -r rel width height <<< "$spec"
  dest="$CHROMIUM_SRC/$rel"
  [[ -f "$dest" ]] || die "New tab favicon resource is missing: $rel"
  tmp="$(mktemp --suffix=.png)"
  if ! rsvg-convert --width "$width" --height "$height" "$FAVICON_SVG" > "$tmp"; then
    rm -f "$tmp"
    die "could not render $rel"
  fi
  if cmp -s "$tmp" "$dest"; then
    ((unchanged+=1))
    rm -f "$tmp"
  else
    cp "$tmp" "$dest"
    rm -f "$tmp"
    ((rewritten+=1))
    log "wrote $rel (${width}x${height}, white TMB New tab icon)"
  fi
done

for rel in \
  chrome/app/theme/chromium/product_logo.svg \
  chrome/app/theme/chromium/product_logo_animation.svg; do
  dest="$CHROMIUM_SRC/$rel"
  if [[ ! -e "$dest" ]]; then
    ((missing+=1))
  elif cmp -s "$ICON_SVG" "$dest"; then
    ((unchanged+=1))
  else
    cp "$ICON_SVG" "$dest"
    ((rewritten+=1))
    log "copied source art to $rel"
  fi
done

log "icons: $rewritten rewritten, $unchanged already current, $missing absent in this checkout"
