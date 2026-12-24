#!/usr/bin/env bash
# Verify TMB packages its own FFmpeg + libva + AMD-only Mesa runtime and that
# the launcher points Chromium at it instead of system media packages.
set -euo pipefail
APP_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd -- "$APP_ROOT/../.." && pwd)"
REAL_DATA="${TMOS_DATA_ROOT_OVERRIDE:-$REPO_ROOT/../TMOS-data}"
fixture_cache="${TMOS_CACHE_ROOT_OVERRIDE:-$REAL_DATA/cache}"
fixture="$(mktemp -d "${TMPDIR:-/tmp}/tmb-media-bundle-test.XXXXXX")"
trap 'rm -rf -- "$fixture"' EXIT
export TMOS_SOURCE_ROOT="$REPO_ROOT" TMOS_DATA_ROOT="$fixture"
export TMOS_OUTPUT_ROOT="$fixture/output" TMOS_WORK_ROOT="$fixture/work"
export TMOS_APP_OUTPUT_ROOT="$fixture/output/apps" TMOS_APP_WORK_ROOT="$fixture/work/apps"
export TMOS_TMOS_OUTPUT_ROOT="$fixture/output/TMOS" TMOS_CACHE_ROOT="$fixture_cache"
export TMOS_LOG_ROOT="$fixture/log" TMOS_TOOLS_ROOT="$fixture/tools"
export TMOS_CLI_SESSION=1
unset TMOS_CLI_EVENT_FILE TMOS_CLI_SCOPE_ENTRY TMOS_GUEST_PROGRESS_FILE

out="$fixture/chromium/out/TMB"
mkdir -p "$out/WidevineCdm/_platform_specific/linux_x64" "$out/locales" "$out/resources"
cat >"$out/chrome" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
chmod 0755 "$out/chrome"
printf 'widevine fixture\n' >"$out/WidevineCdm/_platform_specific/linux_x64/libwidevinecdm.so"
printf '{}\n' >"$out/WidevineCdm/manifest.json"
printf 'en\n' >"$out/locales/en-US.pak"
printf 'fr\n' >"$out/locales/fr.pak"
for file in chrome_crashpad_handler icudtl.dat snapshot_blob.bin v8_context_snapshot.bin \
  resources.pak chrome_100_percent.pak chrome_200_percent.pak libEGL.so libGLESv2.so \
  libvulkan.so.1 libvk_swiftshader.so vk_swiftshader_icd.json headless_command_resources.pak; do
  printf 'fixture %s\n' "$file" >"$out/$file"
done
printf 'fixture\n' >"$out/resources/resources.pak"

dist="$TMOS_APP_WORK_ROOT/TMB/browser"
bash "$APP_ROOT/scripts/package_tmb.sh" "$fixture/chromium/src" "$out" "$dist"

for entry in \
  runtime/ffmpeg/bin/ffmpeg \
  runtime/ffmpeg/bin/ffprobe \
  runtime/ffmpeg/bin/ffplay \
  runtime/ffmpeg/lib/libavcodec.so.63 \
  runtime/ffmpeg/lib/libva.so.2 \
  runtime/ffmpeg/lib/libva-drm.so.2 \
  runtime/mesa/lib64/dri/radeonsi_drv_video.so \
  runtime/mesa/lib64/dri/radeonsi_dri.so \
  runtime/mesa/lib64/libvulkan_radeon.so \
  runtime/mesa/share/vulkan/icd.d/radeon_icd.x86_64.json \
  runtime/mesa/share/drirc.d/00-radeonsi-defaults.conf; do
  [[ -e "$dist/$entry" || -L "$dist/$entry" ]] || { echo "FAIL missing $entry" >&2; exit 1; }
done
[[ -e "$dist/libvulkan.so.1" ]] || { echo 'FAIL missing browser Vulkan loader' >&2; exit 1; }
if find "$dist/runtime/mesa" \( -type f -o -type l \) -print |
    grep -Eq '/(i915|i965|iris|swrast|kms_swrast|virtio_gpu|vmwgfx)[^/]*\.so$'; then
  echo 'FAIL AMD-only Mesa runtime contains an Intel/software/VM driver' >&2
  exit 1
fi
bundled_decoders="$("$dist/runtime/ffmpeg/bin/ffmpeg" -hide_banner -decoders 2>/dev/null || true)"
grep -Eq '^[[:space:]]*[^[:space:]]+[[:space:]]+h264[[:space:]]' <<<"$bundled_decoders" ||
  { echo 'FAIL bundled FFmpeg has no H.264 decoder' >&2; exit 1; }
bundled_encoders="$("$dist/runtime/ffmpeg/bin/ffmpeg" -hide_banner -encoders 2>/dev/null || true)"
grep -Eq '^[[:space:]]*[^[:space:]]+[[:space:]]+h264_vaapi[[:space:]]' <<<"$bundled_encoders" ||
  { echo 'FAIL bundled FFmpeg has no h264_vaapi encoder' >&2; exit 1; }

# The packaged archive must contain the runtime and be free of system paths
# in its launcher.
bash "$APP_ROOT/pack.sh" browser >"$fixture/pack.log"
archive="$TMOS_APP_OUTPUT_ROOT/TMB/browser/tmb-1.0.0.tar.gz"
[[ -s "$archive" ]] || { echo 'FAIL pack did not produce archive' >&2; exit 1; }
tar -tzf "$archive" >"$fixture/archive.txt"
for entry in \
  tmb-1.0.0/runtime/ffmpeg/bin/ffmpeg \
  tmb-1.0.0/runtime/ffmpeg/lib/libavcodec.so.63 \
  tmb-1.0.0/runtime/mesa/lib64/dri/radeonsi_drv_video.so \
  tmb-1.0.0/runtime/mesa/lib64/libvulkan_radeon.so \
  tmb-1.0.0/runtime/mesa/share/vulkan/icd.d/radeon_icd.x86_64.json \
  tmb-1.0.0/libvulkan.so.1; do
  grep -Fxq "$entry" "$fixture/archive.txt" || { echo "FAIL archive missing $entry" >&2; exit 1; }
done
! grep -Fq '/usr/bin/ffmpeg' "$dist/tmb"
grep -Fq 'LIBVA_DRIVERS_PATH="$RUNTIME/mesa/lib64/dri"' "$dist/tmb"
grep -Fq 'VK_DRIVER_FILES="$RUNTIME/mesa/share/vulkan/icd.d/radeon_icd.x86_64.json"' "$dist/tmb"
grep -Fq 'LD_LIBRARY_PATH="$RUNTIME/ffmpeg/lib:$RUNTIME/mesa/lib64' "$dist/tmb"

# The build recipe explicitly keeps Chromium's own H.264/AAC FFmpeg enabled.
grep -Fq 'media_use_ffmpeg = true' "$APP_ROOT/scripts/build_tmb.sh"
grep -Fq 'proprietary_codecs = true' "$APP_ROOT/scripts/build_tmb.sh"
grep -Fq 'ffmpeg_branding = "Chrome"' "$APP_ROOT/scripts/build_tmb.sh"

echo 'test-tmb-bundled-media: ok'
