#!/usr/bin/env bash
# Fetch version configs, FFmpeg-Build and Mesa-Build releases from GitHub, and
# stage the combined bundled media runtime used by TMB/TMS packages.
# No local cache or override environment variables are used.
set -euo pipefail

OUT="${1:?usage: fetch-bundled-media.sh OUTPUT_RUNTIME_DIR [FFMPEG_BUILD_CONF] [MESA_BUILD_CONF]}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK="${RUNNER_TEMP:-/tmp}/tmos-media-fetch"

die() { printf 'fetch-bundled-media: %s\n' "$*" >&2; exit 1; }
rm -rf -- "$WORK"
mkdir -p "$WORK/ffmpeg" "$WORK/mesa" "$WORK/libva/lib64" "$WORK/libva/share/tmos"

FFMPEG_CONFIG="${2:-}"
MESA_CONFIG="${3:-}"
if [[ -z "$FFMPEG_CONFIG" ]]; then
  FFMPEG_CONFIG="$WORK/ffmpeg-build.conf"
  curl -fsSL --retry 3 --retry-delay 2 \
    "https://raw.githubusercontent.com/TM-Forge/FFmpeg-Build/main/ffmpeg-build.conf" \
    -o "$FFMPEG_CONFIG"
fi
if [[ -z "$MESA_CONFIG" ]]; then
  MESA_CONFIG="$WORK/mesa-build.conf"
  curl -fsSL --retry 3 --retry-delay 2 \
    "https://raw.githubusercontent.com/TM-Forge/Mesa-Build/main/mesa-build.conf" \
    -o "$MESA_CONFIG"
fi
[[ -r "$FFMPEG_CONFIG" ]] || die "FFmpeg-Build config not found: $FFMPEG_CONFIG"
[[ -r "$MESA_CONFIG" ]] || die "Mesa-Build config not found: $MESA_CONFIG"

# shellcheck disable=SC1090
source "$FFMPEG_CONFIG"
[[ -n ${FFMPEG_TAG:-} ]] || die "FFMPEG_TAG is missing in $FFMPEG_CONFIG"
[[ -n ${LIBVA_VERSION:-} ]] || die "LIBVA_VERSION is missing in $FFMPEG_CONFIG"
# shellcheck disable=SC1090
source "$MESA_CONFIG"
[[ -n ${MESA_TAG:-} ]] || die "MESA_TAG is missing in $MESA_CONFIG"

"$SCRIPT_DIR/fetch_github_release.sh" FFmpeg-Build "ffmpeg-linux-x64-${FFMPEG_TAG}.tar.gz" \
  "$WORK/ffmpeg.tar.gz" "$FFMPEG_TAG" >/dev/null
"$SCRIPT_DIR/fetch_github_release.sh" Mesa-Build "mesa-linux-x64-${MESA_TAG}.tar.gz" \
  "$WORK/mesa.tar.gz" "$MESA_TAG" >/dev/null

tar -xzf "$WORK/ffmpeg.tar.gz" -C "$WORK/ffmpeg" --strip-components=1
tar -xzf "$WORK/mesa.tar.gz" -C "$WORK/mesa" --strip-components=1

[[ -d "$WORK/ffmpeg/sdk/usr" && -x "$WORK/ffmpeg/bin/ffmpeg" ]] ||
  die "FFmpeg-Build asset layout is invalid"
[[ -d "$WORK/mesa/usr/lib64/dri" && -r "$WORK/mesa/configuration.txt" ]] ||
  die "Mesa-Build asset layout is invalid"

runtime_ffmpeg_tag="$(sed -nE 's/^FFmpeg tag: (.+)$/\1/p' "$WORK/ffmpeg/sdk/VERSION" | head -n1)"
[[ "$runtime_ffmpeg_tag" == "$FFMPEG_TAG" ]] ||
  die "FFmpeg-Build config expects FFmpeg $FFMPEG_TAG, but release asset contains ${runtime_ffmpeg_tag:-unknown}"
runtime_libva="$(sed -nE 's/.*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$WORK/ffmpeg/libva/share/tmos/libva-build-manifest.json" | head -n1)"
[[ "$runtime_libva" == "$LIBVA_VERSION" ]] ||
  die "FFmpeg-Build config expects libva $LIBVA_VERSION, but release asset contains ${runtime_libva:-unknown}"
MESA_TAG_VALUE="$(sed -nE 's/^tag=([^[:space:]]+)$/\1/p' "$WORK/mesa/configuration.txt" | head -n1)"
[[ "$MESA_TAG_VALUE" == "$MESA_TAG" ]] ||
  die "Mesa-Build config expects $MESA_TAG, but release asset contains ${MESA_TAG_VALUE:-unknown}"

cp -a "$WORK/ffmpeg/libva/lib64/." "$WORK/libva/lib64/"
cp -a "$WORK/ffmpeg/libva/share/tmos/." "$WORK/libva/share/tmos/"
cp -a "$WORK/mesa/libdrm/lib64/." "$WORK/libva/lib64/"

export TMOS_FFMPEG_SDK_ROOT="$WORK/ffmpeg/sdk"
export TMOS_FFMPEG_BIN_DIR="$WORK/ffmpeg/bin"
export TMOS_MESA_STAGE="$WORK/mesa/usr"
export TMOS_MESA_TAG="$MESA_TAG_VALUE"
export TMOS_LIBVA_LIB_DIR="$WORK/libva/lib64"
"$SCRIPT_DIR/stage-bundled-media.sh" "$OUT"
