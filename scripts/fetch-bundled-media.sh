#!/usr/bin/env bash
# Download FFmpeg-Build and Mesa-Build release assets selected by their config
# files and stage the combined bundled media runtime used by TMB/TMS packages.
set -euo pipefail

OUT="${1:?usage: fetch-bundled-media.sh OUTPUT_RUNTIME_DIR}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK="${TMOS_MEDIA_FETCH_ROOT:-${RUNNER_TEMP:-/tmp}/tmos-media-fetch}"

FFMPEG_RELEASE_TAG="${FFMPEG_BUILD_TAG:-latest}"
FFMPEG_ASSET_PATTERN='ffmpeg-linux-x64-*.tar.gz'
MESA_RELEASE_TAG="${MESA_BUILD_TAG:-latest}"
MESA_ASSET_PATTERN='mesa-linux-x64-*.tar.gz'
EXPECTED_FFMPEG_TAG=""
EXPECTED_LIBVA_VERSION=""
EXPECTED_MESA_TAG=""

die() { printf 'fetch-bundled-media: %s\n' "$*" >&2; exit 1; }

if [[ -n ${FFMPEG_BUILD_CONFIG:-} ]]; then
  [[ -r "$FFMPEG_BUILD_CONFIG" ]] ||
    die "FFmpeg-Build config not found: $FFMPEG_BUILD_CONFIG"
  # shellcheck disable=SC1090
  source "$FFMPEG_BUILD_CONFIG"
  [[ -n ${FFMPEG_TAG:-} ]] || die "FFMPEG_TAG is missing in $FFMPEG_BUILD_CONFIG"
  [[ -n ${LIBVA_VERSION:-} ]] || die "LIBVA_VERSION is missing in $FFMPEG_BUILD_CONFIG"
  EXPECTED_FFMPEG_TAG="$FFMPEG_TAG"
  EXPECTED_LIBVA_VERSION="$LIBVA_VERSION"
  FFMPEG_RELEASE_TAG="$FFMPEG_TAG"
  FFMPEG_ASSET_PATTERN="ffmpeg-linux-x64-${FFMPEG_TAG}.tar.gz"
fi

if [[ -n ${MESA_BUILD_CONFIG:-} ]]; then
  [[ -r "$MESA_BUILD_CONFIG" ]] ||
    die "Mesa-Build config not found: $MESA_BUILD_CONFIG"
  # shellcheck disable=SC1090
  source "$MESA_BUILD_CONFIG"
  [[ -n ${MESA_TAG:-} ]] || die "MESA_TAG is missing in $MESA_BUILD_CONFIG"
  EXPECTED_MESA_TAG="$MESA_TAG"
  MESA_RELEASE_TAG="$MESA_TAG"
  MESA_ASSET_PATTERN="mesa-linux-x64-${MESA_TAG}.tar.gz"
fi

rm -rf -- "$WORK"
mkdir -p "$WORK/ffmpeg" "$WORK/mesa" "$WORK/libva/lib64" "$WORK/libva/share/tmos"

"$SCRIPT_DIR/fetch_github_release.sh" FFmpeg-Build "$FFMPEG_ASSET_PATTERN" \
  "$WORK/ffmpeg.tar.gz" "$FFMPEG_RELEASE_TAG" >/dev/null
"$SCRIPT_DIR/fetch_github_release.sh" Mesa-Build "$MESA_ASSET_PATTERN" \
  "$WORK/mesa.tar.gz" "$MESA_RELEASE_TAG" >/dev/null

tar -xzf "$WORK/ffmpeg.tar.gz" -C "$WORK/ffmpeg" --strip-components=1
tar -xzf "$WORK/mesa.tar.gz" -C "$WORK/mesa" --strip-components=1

[[ -d "$WORK/ffmpeg/sdk/usr" && -x "$WORK/ffmpeg/bin/ffmpeg" ]] ||
  die "FFmpeg-Build asset layout is invalid"
[[ -d "$WORK/mesa/usr/lib64/dri" && -r "$WORK/mesa/configuration.txt" ]] ||
  die "Mesa-Build asset layout is invalid"

if [[ -n $EXPECTED_FFMPEG_TAG ]]; then
  runtime_ffmpeg_tag="$(sed -nE 's/^FFmpeg tag: (.+)$/\1/p' "$WORK/ffmpeg/sdk/VERSION" | head -n1)"
  [[ "$runtime_ffmpeg_tag" == "$EXPECTED_FFMPEG_TAG" ]] ||
    die "FFmpeg-Build config expects FFmpeg $EXPECTED_FFMPEG_TAG, but release asset contains ${runtime_ffmpeg_tag:-unknown}"
fi
if [[ -n $EXPECTED_LIBVA_VERSION ]]; then
  runtime_libva="$(sed -nE 's/.*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$WORK/ffmpeg/libva/share/tmos/libva-build-manifest.json" | head -n1)"
  [[ "$runtime_libva" == "$EXPECTED_LIBVA_VERSION" ]] ||
    die "FFmpeg-Build config expects libva $EXPECTED_LIBVA_VERSION, but release asset contains ${runtime_libva:-unknown}"
fi

MESA_TAG_VALUE="$(sed -nE 's/^tag=([^[:space:]]+)$/\1/p' "$WORK/mesa/configuration.txt" | head -n1)"
[[ -n "$MESA_TAG_VALUE" ]] || die "Mesa-Build asset configuration.txt has no tag"
if [[ -n $EXPECTED_MESA_TAG && "$MESA_TAG_VALUE" != "$EXPECTED_MESA_TAG" ]]; then
  die "Mesa-Build config expects $EXPECTED_MESA_TAG, but release asset contains $MESA_TAG_VALUE"
fi

cp -a "$WORK/ffmpeg/libva/lib64/." "$WORK/libva/lib64/"
cp -a "$WORK/ffmpeg/libva/share/tmos/." "$WORK/libva/share/tmos/"
cp -a "$WORK/mesa/libdrm/lib64/." "$WORK/libva/lib64/"

export TMOS_FFMPEG_SDK_ROOT="$WORK/ffmpeg/sdk"
export TMOS_FFMPEG_BIN_DIR="$WORK/ffmpeg/bin"
export TMOS_MESA_STAGE="$WORK/mesa/usr"
export TMOS_MESA_TAG="$MESA_TAG_VALUE"
export TMOS_LIBVA_LIB_DIR="$WORK/libva/lib64"
env -u TMOS_MEDIA_RUNTIME_SOURCE "$SCRIPT_DIR/stage-bundled-media.sh" "$OUT"
