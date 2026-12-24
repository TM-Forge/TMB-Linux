#!/usr/bin/env bash
# Download FFmpeg-Build and Mesa-Build release assets and stage the combined
# bundled media runtime used by TMB/TMS packages.
set -euo pipefail

OUT="${1:?usage: fetch-bundled-media.sh OUTPUT_RUNTIME_DIR}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK="${TMOS_MEDIA_FETCH_ROOT:-${RUNNER_TEMP:-/tmp}/tmos-media-fetch}"
FFMPEG_TAG="${FFMPEG_BUILD_TAG:-latest}"
MESA_TAG="${MESA_BUILD_TAG:-latest}"

die() { printf 'fetch-bundled-media: %s\n' "$*" >&2; exit 1; }
rm -rf -- "$WORK"
mkdir -p "$WORK/ffmpeg" "$WORK/mesa" "$WORK/libva/lib64" "$WORK/libva/share/tmos"

"$SCRIPT_DIR/fetch_github_release.sh" FFmpeg-Build 'ffmpeg-linux-x64-*.tar.gz' \
  "$WORK/ffmpeg.tar.gz" "$FFMPEG_TAG" >/dev/null
"$SCRIPT_DIR/fetch_github_release.sh" Mesa-Build 'mesa-linux-x64-*.tar.gz' \
  "$WORK/mesa.tar.gz" "$MESA_TAG" >/dev/null

tar -xzf "$WORK/ffmpeg.tar.gz" -C "$WORK/ffmpeg" --strip-components=1
tar -xzf "$WORK/mesa.tar.gz" -C "$WORK/mesa" --strip-components=1

[[ -d "$WORK/ffmpeg/sdk/usr" && -x "$WORK/ffmpeg/bin/ffmpeg" ]] ||
  die "FFmpeg-Build asset layout is invalid"
[[ -d "$WORK/mesa/usr/lib64/dri" ]] ||
  die "Mesa-Build asset layout is invalid"

cp -a "$WORK/ffmpeg/libva/lib64/." "$WORK/libva/lib64/"
cp -a "$WORK/ffmpeg/libva/share/tmos/." "$WORK/libva/share/tmos/"
cp -a "$WORK/mesa/libdrm/lib64/." "$WORK/libva/lib64/"

MESA_TAG_VALUE="$(sed -nE 's/^tag=([^[:space:]]+)$/\1/p' "$WORK/mesa/configuration.txt" | head -n1)"
export TMOS_FFMPEG_SDK_ROOT="$WORK/ffmpeg/sdk"
export TMOS_FFMPEG_BIN_DIR="$WORK/ffmpeg/bin"
export TMOS_MESA_STAGE="$WORK/mesa/usr"
export TMOS_MESA_TAG="${MESA_TAG_VALUE:-mesa-26.3.2}"
export TMOS_LIBVA_LIB_DIR="$WORK/libva/lib64"
env -u TMOS_MEDIA_RUNTIME_SOURCE "$SCRIPT_DIR/stage-bundled-media.sh" "$OUT"
