#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$ROOT/../.." && pwd)"
source "$ROOT/scripts/tma_ui.sh"
APP_OUTPUT_DIR="$TMOS_APP_OUTPUT_ROOT/TMB"
tma_ui_bootstrap 'TMA PACK' "$REPO_ROOT" "$ROOT/pack.log" "$0" "$@"
tma_ui_begin 'TMA PACK'
tma_plan_singleton "action-${BASHPID}-pack" 'TMA PACK'
[[ $# == 1 && $1 == browser ]] || { echo 'Usage: ./pack.sh browser' >&2; exit 2; }
command -v node >/dev/null || { echo 'error: node is required' >&2; exit 1; }
RUNTIME="$TMOS_APP_WORK_ROOT/TMB/browser"
VERSION=$(cat "$ROOT/APP_VERSION")
[[ $VERSION =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*$ ]] || { echo 'Invalid APP_VERSION.' >&2; exit 1; }
# Always provide the embedded FFmpeg/libva/AMD-Mesa runtime from GitHub
# releases so a direct pack cannot ship a stage without H.264 and bundled
# VA-API/Vulkan drivers.
if [[ ! -x "$RUNTIME/runtime/ffmpeg/bin/ffmpeg" ]]; then
    "$ROOT/scripts/fetch-bundled-media.sh" "$RUNTIME/runtime"
fi
for file in tmb tmb-bin TMB.desktop tmb.svg icudtl.dat resources.pak; do
    [[ -s "$RUNTIME/$file" ]] || { printf 'Missing browser runtime: %s\n' "$RUNTIME/$file" >&2; exit 1; }
done
for file in \
    runtime/ffmpeg/bin/ffmpeg runtime/ffmpeg/bin/ffprobe runtime/ffmpeg/bin/ffplay \
    runtime/ffmpeg/media-stack-versions.txt \
    runtime/mesa/lib64/dri/radeonsi_drv_video.so \
    runtime/mesa/lib64/dri/radeonsi_dri.so \
    runtime/mesa/lib64/libvulkan_radeon.so \
    runtime/mesa/share/vulkan/icd.d/radeon_icd.x86_64.json; do
    [[ -e "$RUNTIME/$file" ]] || { printf 'Missing bundled media runtime: %s\n' "$RUNTIME/$file" >&2; exit 1; }
done
compgen -G "$RUNTIME/runtime/ffmpeg/lib/libavcodec.so*" >/dev/null ||
    { echo 'Missing bundled libavcodec in runtime/ffmpeg/lib' >&2; exit 1; }
bundled_decoders="$("$RUNTIME/runtime/ffmpeg/bin/ffmpeg" -hide_banner -decoders 2>/dev/null || true)"
grep -Eq '^[[:space:]]*[^[:space:]]+[[:space:]]+h264[[:space:]]' <<<"$bundled_decoders" ||
    { echo 'Bundled FFmpeg does not provide the H.264 decoder' >&2; exit 1; }
bundled_encoders="$("$RUNTIME/runtime/ffmpeg/bin/ffmpeg" -hide_banner -encoders 2>/dev/null || true)"
grep -Eq '^[[:space:]]*[^[:space:]]+[[:space:]]+h264_vaapi[[:space:]]' <<<"$bundled_encoders" ||
    { echo 'Bundled FFmpeg does not provide the h264_vaapi encoder' >&2; exit 1; }
if find "$RUNTIME/runtime/mesa" \( -type f -o -type l \) -print | grep -Eq '/(i915|i965|iris|swrast|kms_swrast|virtio_gpu|vmwgfx)[^/]*\.so$'; then
    echo 'Bundled Mesa runtime contains a non-AMD/software driver' >&2; exit 1
fi
rm -rf -- "$RUNTIME/extensions"
"$ROOT/scripts/install_tmb_desktop.sh" "$RUNTIME" --stage-only
printf '%s\n' "$VERSION" >"$RUNTIME/APP_VERSION"
cp -f "$ROOT/install.sh" "$RUNTIME/install.sh"
chmod 0755 "$RUNTIME/install.sh"
node "$ROOT/scripts/prepare_app_bundle.cjs" "$RUNTIME" tmb "$VERSION"
OUT="$APP_OUTPUT_DIR/browser"
mkdir -p "$OUT"
ARCHIVE="$OUT/tmb-$VERSION.tar.gz"
temporary=$(mktemp "$OUT/.tmb-package.XXXXXX")
trap 'rm -f -- "$temporary"' EXIT
# Include the complete staged runtime, rather than maintaining a second list.
tar -C "$RUNTIME" --transform="flags=r;s,^\.,tmb-$VERSION," -czf "$temporary" .
chmod 0644 "$temporary"
mv -f -- "$temporary" "$ARCHIVE"
printf 'Packed browser: %s\n' "$ARCHIVE"
