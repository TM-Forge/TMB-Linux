#!/usr/bin/env bash
# Owner: Time And Time Studio
# Stage the TMS-private FFmpeg + AMD-only Mesa runtime inside the app bundle.
#
# The TMOS build system already produces the pinned media stack (FFmpeg n9.1,
# libva 2.24.1, Mesa 26.3.2 AMD only). TMS embeds those built payloads so the
# app no longer depends on /usr/bin/ffmpeg or the system Mesa/VA-API drivers.
# Set TMOS_FFMPEG_SDK_ROOT / TMOS_MESA_STAGE / TMOS_LIBVA_LIB_DIR to point at
# freshly rebuilt payloads when using the old build scripts.
set -euo pipefail

OUT="${1:?usage: stage-bundled-media.sh OUTPUT_RUNTIME_DIR}"
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd -- "$ROOT/../.." && pwd)"
die() { printf 'stage-bundled-media: %s\n' "$*" >&2; exit 1; }

# A prebuilt runtime can come from another TM-Forge release (for example
# the runtime embedded in TMB-Linux). Validate and copy it verbatim.
if [[ -n ${TMOS_MEDIA_RUNTIME_SOURCE:-} ]]; then
  [[ -d $TMOS_MEDIA_RUNTIME_SOURCE ]] ||
    die "TMOS_MEDIA_RUNTIME_SOURCE is not a directory: $TMOS_MEDIA_RUNTIME_SOURCE"
  rm -rf -- "$OUT"
  mkdir -p "$OUT"
  cp -a -- "$TMOS_MEDIA_RUNTIME_SOURCE/." "$OUT/"
  for required in \
    ffmpeg/bin/ffmpeg ffmpeg/bin/ffprobe ffmpeg/bin/ffplay \
    ffmpeg/media-stack-versions.txt \
    mesa/lib64/dri/radeonsi_drv_video.so mesa/lib64/dri/radeonsi_dri.so \
    mesa/lib64/libvulkan_radeon.so \
    mesa/share/vulkan/icd.d/radeon_icd.x86_64.json; do
    [[ -e "$OUT/$required" ]] || die "prebuilt media runtime is missing $required"
  done
  ffmpeg_version="$("$OUT/ffmpeg/bin/ffmpeg" -hide_banner -version 2>/dev/null | head -n1 || true)"
  [[ "$ffmpeg_version" == ffmpeg\ version\ * ]] ||
    die 'prebuilt media runtime has an unusable ffmpeg binary'
  printf 'Staged bundled runtime from %s\n' "$TMOS_MEDIA_RUNTIME_SOURCE"
  exit 0
fi

choose_data_root() {
  local candidate
  local candidates=()
  [[ -n ${TMOS_DATA_ROOT:-} ]] && candidates+=("$TMOS_DATA_ROOT")
  if [[ -n ${TMOS_CACHE_ROOT:-} ]]; then
    candidates+=("$(cd -- "${TMOS_CACHE_ROOT%/}/.." 2>/dev/null && pwd || true)")
  fi
  candidates+=("$REPO_ROOT/../TMOS-data" "$REPO_ROOT/../../TMOS-data")
  for candidate in "${candidates[@]}"; do
    [[ -n $candidate && -d $candidate ]] || continue
    [[ -d "$candidate/sdk" || -d "$candidate/work/mesa" || -d "$candidate/work/TMOS" || -d "$candidate/output/TMOS" ]] || continue
    printf '%s\n' "$candidate"
    return 0
  done
  return 1
}
DATA_ROOT="$(choose_data_root || true)"
if [[ -z $DATA_ROOT && -z ${TMOS_FFMPEG_SDK_ROOT:-} && -z ${TMOS_MESA_STAGE:-} && -z ${TMOS_LIBVA_LIB_DIR:-} && -z ${TMOS_FFMPEG_BIN_DIR:-} ]]; then
  die 'TMOS-data root not found (needed for the old FFmpeg/Mesa build payloads)'
fi

release_candidates() {
  local r
  if [[ -n ${TMOS_FEDORA_RELEASE:-} ]]; then
    printf '%s\n' "$TMOS_FEDORA_RELEASE"
  fi
  for r in 44 45 46; do printf '%s\n' "$r"; done
  if command -v rpm >/dev/null 2>&1; then
    r="$(rpm -E '%{fedora}' 2>/dev/null || true)"
    [[ $r =~ ^[0-9]+$ ]] && printf '%s\n' "$r"
  fi
}

find_ffmpeg_sdk() {
  local rel tag candidate
  local tags=()
  [[ -n ${TMOS_FFMPEG_TAG:-} ]] && tags+=("$TMOS_FFMPEG_TAG")
  tags+=(n9.1 n9.0 n8.1.3)
  if [[ -n ${TMOS_FFMPEG_SDK_ROOT:-} && -s "$TMOS_FFMPEG_SDK_ROOT/VERSION" ]]; then
    printf '%s\n' "$TMOS_FFMPEG_SDK_ROOT"
    return 0
  fi
  while IFS= read -r rel; do
    for tag in "${tags[@]}"; do
      candidate="$DATA_ROOT/sdk/fedora-$rel/ffmpeg/$tag"
      if [[ -s "$candidate/VERSION" && -e "$candidate/usr/lib64/libavcodec.so" ]]; then
        printf '%s\n' "$candidate"
        return 0
      fi
    done
  done < <(release_candidates | awk '!seen[$0]++')
  for candidate in "$DATA_ROOT"/sdk/fedora-*/ffmpeg/n* "$DATA_ROOT"/sdk/amd-media/ffmpeg; do
    [[ -s "$candidate/VERSION" && -e "$candidate/usr/lib64/libavcodec.so" ]] || continue
    printf '%s\n' "$candidate"
    return 0
  done
  return 1
}

SDK="$(find_ffmpeg_sdk)" || die 'FFmpeg SDK is missing; build FFmpeg with the old build system first'
FFMPEG_TAG="$(sed -nE 's/^FFmpeg tag: (n[0-9]+[.][0-9]+([.][0-9]+)?)$/\1/p' "$SDK/VERSION" | head -n1)"
FFMPEG_COMMIT="$(sed -nE 's/^FFmpeg commit: ([0-9a-f]{40})$/\1/p' "$SDK/VERSION" | head -n1)"
[[ $FFMPEG_TAG =~ ^n[0-9]+\.[0-9]+([.][0-9]+)?$ && $FFMPEG_COMMIT =~ ^[0-9a-f]{40}$ ]] ||
  die "FFmpeg SDK does not identify a stable release: $SDK/VERSION"

find_libva_dir() {
  local rel candidate
  if [[ -n ${TMOS_LIBVA_LIB_DIR:-} && -d $TMOS_LIBVA_LIB_DIR ]]; then
    printf '%s\n' "$TMOS_LIBVA_LIB_DIR"
    return 0
  fi
  while IFS= read -r rel; do
    for candidate in \
      "$DATA_ROOT/sdk/fedora-$rel/libva/2.24.1/usr/lib64" \
      "$DATA_ROOT/sdk/fedora-$rel/libva/2.23.0/usr/lib64" \
      "$DATA_ROOT/sdk/libva/2.24.1/usr/lib64" \
      "$DATA_ROOT/sdk/libva/2.23.0/usr/lib64"; do
      if [[ -L "$candidate/libva.so.2" || -e "$candidate/libva.so.2" ]] &&
         [[ -L "$candidate/libva-drm.so.2" || -e "$candidate/libva-drm.so.2" ]]; then
        printf '%s\n' "$candidate"
        return 0
      fi
    done
  done < <(release_candidates | awk '!seen[$0]++')
  for candidate in "$DATA_ROOT"/work/TMOS/fedora-*/libva/*/stage/usr/lib64 "$DATA_ROOT"/work/TMOS/fedora-*/libva/*/payload/usr/lib64; do
    [[ -e "$candidate/libva.so.2" && -e "$candidate/libva-drm.so.2" ]] || continue
    printf '%s\n' "$candidate"
    return 0
  done
  return 1
}

find_ffmpeg_bins() {
  local rel candidate
  if [[ -n ${TMOS_FFMPEG_BIN_DIR:-} && -x "$TMOS_FFMPEG_BIN_DIR/ffmpeg" ]]; then
    printf '%s\n' "$TMOS_FFMPEG_BIN_DIR"
    return 0
  fi
  while IFS= read -r rel; do
    for candidate in \
      "$DATA_ROOT/work/TMOS/fedora-$rel/ffmpeg/$FFMPEG_TAG/payload/usr/bin" \
      "$DATA_ROOT/work/TMOS/amd-media/payload/usr/bin"; do
      [[ -x "$candidate/ffmpeg" ]] || continue
      if "$candidate/ffmpeg" -hide_banner -version 2>/dev/null | head -n1 | grep -q "version $FFMPEG_TAG"; then
        printf '%s\n' "$candidate"
        return 0
      fi
    done
  done < <(release_candidates | awk '!seen[$0]++')
  return 1
}

find_mesa_stage() {
  local rel candidate
  if [[ -n ${TMOS_MESA_STAGE:-} && -d $TMOS_MESA_STAGE ]]; then
    printf '%s\n' "$TMOS_MESA_STAGE"
    return 0
  fi
  while IFS= read -r rel; do
    for candidate in "$DATA_ROOT"/work/mesa/fedora-"$rel"/mesa-*/stage/usr; do
      [[ -e "$candidate/lib64/dri/radeonsi_drv_video.so" && -e "$candidate/lib64/libvulkan_radeon.so" ]] || continue
      printf '%s\n' "$candidate"
      return 0
    done
  done < <(release_candidates | awk '!seen[$0]++')
  for candidate in "$DATA_ROOT"/work/mesa/fedora-*/mesa-*/stage/usr; do
    [[ -e "$candidate/lib64/dri/radeonsi_drv_video.so" && -e "$candidate/lib64/libvulkan_radeon.so" ]] || continue
    printf '%s\n' "$candidate"
    return 0
  done
  return 1
}

TEMP_DIRS=()
cleanup() {
  local d
  for d in "${TEMP_DIRS[@]}"; do [[ -z $d ]] || rm -rf -- "$d"; done
}
trap cleanup EXIT

extract_rpm() {
  local rpm=$1 dest=$2
  [[ -s $rpm ]] || return 1
  command -v rpm2cpio >/dev/null 2>&1 && command -v cpio >/dev/null 2>&1 || return 1
  mkdir -p "$dest"
  rpm2cpio "$rpm" | (cd "$dest" && cpio -idm --quiet) || return 1
}

rm -rf -- "$OUT"
mkdir -p "$OUT/ffmpeg/bin" "$OUT/ffmpeg/lib" "$OUT/ffmpeg/libexec" \
  "$OUT/mesa/lib64/dri" "$OUT/mesa/lib64/gbm" \
  "$OUT/mesa/share/drirc.d" "$OUT/mesa/share/glvnd/egl_vendor.d" \
  "$OUT/mesa/share/vulkan/icd.d"

# --- FFmpeg shared libraries + DRM libva runtime -----------------------------
for library in "$SDK"/usr/lib64/lib*.so*; do
  [[ -e $library || -L $library ]] || continue
  cp -a -- "$library" "$OUT/ffmpeg/lib/"
done
[[ -e "$OUT/ffmpeg/lib/libavcodec.so.63" || -e "$OUT/ffmpeg/lib/libavcodec.so" ]] ||
  die "FFmpeg SDK is missing libavcodec: $SDK"
if [[ -d "$SDK/usr/include" ]]; then
  mkdir -p "$OUT/ffmpeg/include"
  cp -a -- "$SDK/usr/include/." "$OUT/ffmpeg/include/"
fi
if [[ -d "$SDK/usr/lib64/pkgconfig" ]]; then
  mkdir -p "$OUT/ffmpeg/pkgconfig"
  cp -a -- "$SDK/usr/lib64/pkgconfig/." "$OUT/ffmpeg/pkgconfig/"
fi
printf 'FFmpeg tag: %s\nFFmpeg commit: %s\n' "$FFMPEG_TAG" "$FFMPEG_COMMIT" >"$OUT/ffmpeg/VERSION"

LIBVA_DIR="$(find_libva_dir || true)"
LIBVA_VERSION=""
LIBVA_COMMIT=""
if [[ -n $LIBVA_DIR ]]; then
  for library in "$LIBVA_DIR"/libva.so* "$LIBVA_DIR"/libva-drm.so* "$LIBVA_DIR"/libdrm*.so*; do
    [[ -e $library || -L $library ]] || continue
    cp -a -- "$library" "$OUT/ffmpeg/lib/"
  done
  for manifest in \
    "${LIBVA_DIR%/lib64}/share/tmos/libva-build-manifest.json" \
    "$DATA_ROOT/sdk/fedora-44/libva/2.24.1/usr/share/tmos/libva-build-manifest.json" \
    "$DATA_ROOT/sdk/fedora-44/libva/2.23.0/usr/share/tmos/libva-build-manifest.json" \
    "$DATA_ROOT/sdk/libva/2.24.1/usr/share/tmos/libva-build-manifest.json" \
    "$DATA_ROOT/sdk/libva/2.23.0/usr/share/tmos/libva-build-manifest.json"; do
    if [[ -s $manifest ]]; then
      cp -- "$manifest" "$OUT/ffmpeg/libva-build-manifest.json"
      LIBVA_VERSION="$(sed -nE 's/.*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$manifest" | head -n1)"
      LIBVA_COMMIT="$(sed -nE 's/.*"commit"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$manifest" | head -n1)"
      break
    fi
  done
else
  LIBVA_TMP="$(mktemp -d "${TMPDIR:-/tmp}/tms-libva-rpm.XXXXXX")"
  TEMP_DIRS+=("$LIBVA_TMP")
  if extract_rpm "$DATA_ROOT/output/TMOS/packages/tmos-libva.rpm" "$LIBVA_TMP"; then
    for library in "$LIBVA_TMP"/usr/lib64/libva.so* "$LIBVA_TMP"/usr/lib64/libva-drm.so*; do
      [[ -e $library || -L $library ]] || continue
      cp -a -- "$library" "$OUT/ffmpeg/lib/"
    done
    [[ -s "$LIBVA_TMP/usr/share/tmos/libva-build-manifest.json" ]] &&
      cp -- "$LIBVA_TMP/usr/share/tmos/libva-build-manifest.json" "$OUT/ffmpeg/libva-build-manifest.json"
  fi
fi
[[ -e "$OUT/ffmpeg/lib/libva.so.2" && -e "$OUT/ffmpeg/lib/libva-drm.so.2" ]] ||
  die 'libva DRM runtime is missing; build libva with the old build system first'

# --- FFmpeg executables (ffmpeg/ffprobe/ffplay) ------------------------------
FFMPEG_BIN_DIR="$(find_ffmpeg_bins || true)"
BIN_TEMP=""
if [[ -z $FFMPEG_BIN_DIR ]]; then
  BIN_TEMP="$(mktemp -d "${TMPDIR:-/tmp}/tms-ffmpeg-rpm.XXXXXX")"
  TEMP_DIRS+=("$BIN_TEMP")
  if extract_rpm "$DATA_ROOT/output/TMOS/packages/tmos-ffmpeg.rpm" "$BIN_TEMP"; then
    FFMPEG_BIN_DIR="$BIN_TEMP/usr/bin"
  fi
fi
[[ -n $FFMPEG_BIN_DIR && -x "$FFMPEG_BIN_DIR/ffmpeg" ]] ||
  die "FFmpeg executables are missing for $FFMPEG_TAG; build FFmpeg with the old build system first"
for tool in ffmpeg ffprobe ffplay; do
  [[ -x "$FFMPEG_BIN_DIR/$tool" ]] || die "FFmpeg tool is missing: $tool"
  cp -a -- "$FFMPEG_BIN_DIR/$tool" "$OUT/ffmpeg/libexec/$tool"
done
if [[ -n $BIN_TEMP && -d "$BIN_TEMP/usr/share/licenses/tmos-ffmpeg" ]]; then
  mkdir -p "$OUT/ffmpeg/licenses"
  cp -a -- "$BIN_TEMP/usr/share/licenses/tmos-ffmpeg/." "$OUT/ffmpeg/licenses/"
fi
for tool in ffmpeg ffprobe ffplay; do
  cat >"$OUT/ffmpeg/bin/$tool" <<'WRAPPER'
#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RUNTIME="$(cd -- "$HERE/../.." && pwd)"
export LD_LIBRARY_PATH="$RUNTIME/ffmpeg/lib:$RUNTIME/mesa/lib64:/usr/lib64:/usr/lib"
export LIBVA_DRIVER_NAME=radeonsi
export LIBVA_DRIVERS_PATH="$RUNTIME/mesa/lib64/dri"
export LIBGL_DRIVERS_PATH="$RUNTIME/mesa/lib64/dri"
export GBM_BACKENDS_PATH="$RUNTIME/mesa/lib64/gbm"
export __EGL_VENDOR_LIBRARY_FILENAMES="$RUNTIME/mesa/share/glvnd/egl_vendor.d/50_mesa.json"
export VK_DRIVER_FILES="$RUNTIME/mesa/share/vulkan/icd.d/radeon_icd.x86_64.json"
export VK_ICD_FILENAMES="$VK_DRIVER_FILES"
unset LD_PRELOAD LD_AUDIT LD_ORIGIN_PATH
exec "$RUNTIME/ffmpeg/libexec/__TOOL__" "$@"
WRAPPER
  sed -i "s|__TOOL__|$tool|" "$OUT/ffmpeg/bin/$tool"
  chmod 0755 "$OUT/ffmpeg/bin/$tool"
done
chmod 0755 "$OUT/ffmpeg/libexec/"*
if [[ -n $BIN_TEMP ]]; then
  cp -a -- "$BIN_TEMP/usr/share/tmos/media-stack-versions.txt" "$OUT/ffmpeg/media-stack-versions.txt" 2>/dev/null || true
  cp -a -- "$BIN_TEMP/usr/share/tmos/ffmpeg-build-fingerprint.txt" "$OUT/ffmpeg/ffmpeg-build-fingerprint.txt" 2>/dev/null || true
  cp -a -- "$BIN_TEMP/usr/share/tmos/ffmpeg-build-fingerprint.sha256" "$OUT/ffmpeg/ffmpeg-build-fingerprint.sha256" 2>/dev/null || true
fi
{
  printf 'FFmpeg: FFmpeg/FFmpeg %s (%s)\n' "$FFMPEG_TAG" "$FFMPEG_COMMIT"
  if [[ -n $LIBVA_VERSION ]]; then
    printf 'libva: %s (%s)\n' "$LIBVA_VERSION" "${LIBVA_COMMIT:-unknown}"
  fi
  printf 'Video: VA-API H.264 decode and hardware encoding enabled (bundled AMD runtime)\n'
} >"$OUT/ffmpeg/media-stack-versions.txt"
"$OUT/ffmpeg/bin/ffmpeg" -hide_banner -version 2>/dev/null | head -n1 | grep -q "version $FFMPEG_TAG" ||
  die "bundled ffmpeg does not run as $FFMPEG_TAG"
"$OUT/ffmpeg/bin/ffprobe" -hide_banner -version 2>/dev/null | head -n1 | grep -q "version $FFMPEG_TAG" ||
  die "bundled ffprobe does not run as $FFMPEG_TAG"
"$OUT/ffmpeg/bin/ffplay" -hide_banner -version 2>/dev/null | head -n1 | grep -q "version $FFMPEG_TAG" ||
  die "bundled ffplay does not run as $FFMPEG_TAG"

# --- AMD-only Mesa (radeonsi VA-API + RADV Vulkan + EGL/GBM) ------------------
MESA_USR="$(find_mesa_stage || true)"
MESA_TMP=""
MESA_TAG="${TMOS_MESA_TAG:-}"
if [[ -z $MESA_USR ]]; then
  MESA_TMP="$(mktemp -d "${TMPDIR:-/tmp}/tms-mesa-rpm.XXXXXX")"
  TEMP_DIRS+=("$MESA_TMP")
  mesa_rpm="$(find "$DATA_ROOT/work/TMOS/amd-mesa-rpm/RPMS" "$DATA_ROOT/output/TMOS/packages" -name 'tmos-amd-mesa-*.rpm' -type f 2>/dev/null | head -n1 || true)"
  if [[ -n $mesa_rpm ]] && extract_rpm "$mesa_rpm" "$MESA_TMP"; then
    MESA_USR="$MESA_TMP/usr"
  fi
fi
[[ -n $MESA_USR && -d "$MESA_USR/lib64/dri" ]] ||
  die 'AMD Mesa payload is missing; build AMD Mesa with the old build system first'

for item in "$MESA_USR/lib64/dri/"*; do
  [[ -e $item || -L $item ]] || continue
  cp -a -- "$item" "$OUT/mesa/lib64/dri/"
done
for item in "$MESA_USR/lib64/gbm/"*; do
  [[ -e $item || -L $item ]] || continue
  cp -a -- "$item" "$OUT/mesa/lib64/gbm/"
done
for item in "$MESA_USR/lib64"/*.so*; do
  [[ -e $item || -L $item ]] || continue
  base="$(basename -- "$item")"
  [[ $base == libRusticl* ]] && continue
  cp -a -- "$item" "$OUT/mesa/lib64/"
done
[[ -d "$MESA_USR/share/drirc.d" ]] && cp -a -- "$MESA_USR/share/drirc.d/." "$OUT/mesa/share/drirc.d/"
if [[ -d "$MESA_USR/share/glvnd/egl_vendor.d" ]]; then
  cp -a -- "$MESA_USR/share/glvnd/egl_vendor.d/." "$OUT/mesa/share/glvnd/egl_vendor.d/"
fi
if [[ -d "$MESA_USR/share/vulkan/icd.d" ]]; then
  for json in "$MESA_USR/share/vulkan/icd.d/"*.json; do
    [[ -e $json ]] || continue
    base="$(basename -- "$json")"
    [[ $base == *intel* ]] && continue
    cp -a -- "$json" "$OUT/mesa/share/vulkan/icd.d/$base"
    # The bundle can live in any directory, so resolve the RADV ICD relative
    # to LD_LIBRARY_PATH (the Mesa lib64 directory) instead of /usr/lib64.
    sed -i 's|"library_path"[[:space:]]*:[[:space:]]*"[^"]*"|"library_path": "libvulkan_radeon.so"|' \
      "$OUT/mesa/share/vulkan/icd.d/$base"
  done
fi

if find "$OUT/mesa" \( -type f -o -type l \) -print | grep -Eq '/(i915|i965|iris|swrast|kms_swrast|virtio_gpu|vmwgfx)[^/]*\.so$'; then
  die 'AMD-only Mesa stage unexpectedly contains an Intel/software/VM driver'
fi
[[ -e "$OUT/mesa/lib64/dri/radeonsi_drv_video.so" && -e "$OUT/mesa/lib64/dri/radeonsi_dri.so" ]] ||
  die 'AMD Mesa stage is missing radeonsi VA-API/DRI drivers'
[[ -e "$OUT/mesa/lib64/libvulkan_radeon.so" && -e "$OUT/mesa/share/vulkan/icd.d/radeon_icd.x86_64.json" ]] ||
  die 'AMD Mesa stage is missing RADV Vulkan'
gallium="$(find "$OUT/mesa/lib64" -maxdepth 1 -type f -name 'libgallium-*.so' -print -quit)"
[[ -n $gallium ]] || die 'AMD Mesa stage is missing libgallium'
mesa_version="${gallium##*/libgallium-}"
mesa_version="${mesa_version%.so}"
mesa_pkg_root="$(cd -- "${MESA_USR%/usr}" && pwd)"
mesa_config=""
for candidate in "$mesa_pkg_root/configuration.txt" "$mesa_pkg_root/../configuration.txt"; do
  if [[ -s $candidate ]]; then mesa_config="$candidate"; break; fi
done
mesa_commit=""
if [[ -n $mesa_config ]]; then
  [[ -n $MESA_TAG ]] || MESA_TAG="$(sed -nE 's/^tag=([^[:space:]]+)$/\1/p' "$mesa_config" | head -n1)"
  mesa_commit="$(sed -nE 's/^commit=([0-9a-f]{40})$/\1/p' "$mesa_config" | head -n1)"
fi
[[ -n $MESA_TAG ]] || MESA_TAG="mesa-$mesa_version"
printf '{"tag":"%s","version":"%s","commit":"%s","gallium_drivers":"radeonsi","vulkan_drivers":"amd","vaapi_driver":"radeonsi","vulkan_icd":"share/vulkan/icd.d/radeon_icd.x86_64.json"}\n' \
  "$MESA_TAG" "$mesa_version" "${mesa_commit:-unknown}" >"$OUT/mesa/manifest.json"
[[ -s "$OUT/mesa/share/vulkan/icd.d/radeon_icd.x86_64.json" ]] ||
  die 'AMD Vulkan ICD JSON is missing'

printf 'Staged bundled runtime: FFmpeg %s (%s), libva %s, AMD Mesa %s (%s)\n' \
  "$FFMPEG_TAG" "$FFMPEG_COMMIT" "${LIBVA_VERSION:-unknown}" "$mesa_version" "${mesa_commit:-unknown}"
