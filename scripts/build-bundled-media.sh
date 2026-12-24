#!/usr/bin/env bash
# Build the embedded FFmpeg + libva + AMD-only Mesa runtime from source.
# Used by GitHub Actions (no local TMOS-data build cache is required).
#
# Pinned versions match the TMOS media lock:
#   FFmpeg n9.1, libva 2.24.1, Mesa 26.3.2 (AMD radeonsi + RADV only)
set -euo pipefail

OUT="${1:?usage: build-bundled-media.sh OUTPUT_RUNTIME_DIR}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${TMOS_MEDIA_BUILD_ROOT:-${RUNNER_TEMP:-/tmp}/tmos-media-build}"
JOBS="${TMOS_MEDIA_JOBS:-$(nproc)}"
FFMPEG_TAG="${TMOS_FFMPEG_TAG:-n9.1}"
FFMPEG_COMMIT="${TMOS_FFMPEG_COMMIT:-74e4393595cf2b5857f0da925c4e0dd74ea306e5}"
MESA_TAG="${TMOS_MESA_TAG:-mesa-26.3.2}"
MESA_COMMIT="${TMOS_MESA_COMMIT:-959338a325b2ef29977b68cd67fd34df39a97093}"
LIBDRM_VERSION="${TMOS_LIBDRM_VERSION:-2.4.134}"
LIBDRM_TAG="${TMOS_LIBDRM_TAG:-libdrm-$LIBDRM_VERSION}"
WAYLAND_PROTOCOLS_VERSION="${TMOS_WAYLAND_PROTOCOLS_VERSION:-1.49}"
LIBVA_VERSION="${TMOS_LIBVA_VERSION:-2.24.1}"
LIBVA_COMMIT="${TMOS_LIBVA_COMMIT:-710eb465c6277ee2cac3e6948767b01eebe7e77a}"

log() { printf 'build-bundled-media: %s\n' "$*" >&2; }
die() { printf 'build-bundled-media: %s\n' "$*" >&2; exit 1; }

NINJA_BIN="${NINJA:-ninja}"
for tool in git make cc c++ meson "$NINJA_BIN" pkg-config; do
  command -v "$tool" >/dev/null || die "required build tool missing: $tool"
done
mkdir -p "$ROOT"

clone_tag() {
  local repo=$1 tag=$2 dest=$3
  if [[ ! -d "$dest/.git" ]]; then
    rm -rf -- "$dest"
    git config --global --add safe.directory '*' 2>/dev/null || true
    git clone --depth 1 --single-branch --branch "$tag" "$repo" "$dest"
  fi
  git -C "$dest" fetch --depth 1 origin "refs/tags/$tag" 2>/dev/null || true
  git -C "$dest" checkout --force --detach "$(git -C "$dest" rev-parse "refs/tags/$tag" 2>/dev/null || printf HEAD)"
}

# --- libdrm (needed by Mesa 26.3.2 >= 2.4.133 and FFmpeg VA-API) --------------
LIBDRM_SRC="$ROOT/libdrm-src-$LIBDRM_VERSION"
LIBDRM_BUILD="$ROOT/libdrm-build-$LIBDRM_VERSION"
LIBDRM_STAGE="$ROOT/libdrm-stage-$LIBDRM_VERSION"
clone_tag https://gitlab.freedesktop.org/mesa/drm.git "$LIBDRM_TAG" "$LIBDRM_SRC"
log "building libdrm $LIBDRM_VERSION"
rm -rf -- "$LIBDRM_BUILD" "$LIBDRM_STAGE"
meson setup "$LIBDRM_BUILD" "$LIBDRM_SRC" \
  --prefix=/usr --libdir=lib64 --buildtype=release --wrap-mode=nodownload \
  -Dtests=false -Dinstall-test-programs=false -Dman-pages=disabled \
  -Dvalgrind=disabled -Dcairo-tests=disabled -Dudev=false \
  -Damdgpu=enabled -Dradeon=enabled -Dintel=disabled -Dnouveau=disabled \
  -Dvmwgfx=disabled -Domap=disabled -Dexynos=disabled -Dfreedreno=disabled \
  -Dtegra=disabled -Dvc4=disabled -Detnaviv=disabled
"$NINJA_BIN" -C "$LIBDRM_BUILD" -j"$JOBS"
DESTDIR="$LIBDRM_STAGE" meson install -C "$LIBDRM_BUILD"
LIBDRM_PAYLOAD="$ROOT/libdrm-payload-$LIBDRM_VERSION"
rm -rf -- "$LIBDRM_PAYLOAD"
mkdir -p "$LIBDRM_PAYLOAD/usr/lib64" "$LIBDRM_PAYLOAD/usr/share/tmos"
for library in "$LIBDRM_STAGE/usr/lib64"/libdrm*.so*; do
  [[ -e $library || -L $library ]] || continue
  cp -a -- "$library" "$LIBDRM_PAYLOAD/usr/lib64/"
done
printf '{"version":"%s","tag":"%s"}\n' "$LIBDRM_VERSION" "$LIBDRM_TAG" \
  >"$LIBDRM_PAYLOAD/usr/share/tmos/libdrm-build-manifest.json"
LIBDRM_SDK="$ROOT/libdrm-sdk-$LIBDRM_VERSION"
rm -rf -- "$LIBDRM_SDK"
mkdir -p "$LIBDRM_SDK/usr/include" "$LIBDRM_SDK/usr/lib64/pkgconfig"
cp -a "$LIBDRM_STAGE/usr/include/." "$LIBDRM_SDK/usr/include/"
cp -a "$LIBDRM_STAGE/usr/lib64"/libdrm*.so* "$LIBDRM_SDK/usr/lib64/"
for pc in "$LIBDRM_STAGE"/usr/lib64/pkgconfig/*.pc; do
  [[ -e $pc ]] || continue
  base="$(basename "$pc")"
  cp -a "$pc" "$LIBDRM_SDK/usr/lib64/pkgconfig/$base"
  sed -i "s|^prefix=/usr$|prefix=$LIBDRM_SDK/usr|" "$LIBDRM_SDK/usr/lib64/pkgconfig/$base"
done

# --- wayland-protocols (Mesa 26.3.2 requires >= 1.49) -----------------------
WP_SRC="$ROOT/wayland-protocols-src-$WAYLAND_PROTOCOLS_VERSION"
WP_BUILD="$ROOT/wayland-protocols-build-$WAYLAND_PROTOCOLS_VERSION"
WP_STAGE="$ROOT/wayland-protocols-stage-$WAYLAND_PROTOCOLS_VERSION"
clone_tag https://gitlab.freedesktop.org/wayland/wayland-protocols.git "$WAYLAND_PROTOCOLS_VERSION" "$WP_SRC"
log "installing wayland-protocols $WAYLAND_PROTOCOLS_VERSION"
rm -rf -- "$WP_BUILD" "$WP_STAGE"
meson setup "$WP_BUILD" "$WP_SRC" \
  --prefix=/usr --libdir=lib64 --buildtype=release --wrap-mode=nodownload \
  -Dtests=false
DESTDIR="$WP_STAGE" meson install -C "$WP_BUILD"
WP_SDK="$ROOT/wayland-protocols-sdk-$WAYLAND_PROTOCOLS_VERSION"
rm -rf -- "$WP_SDK"
mkdir -p "$WP_SDK/usr/share/pkgconfig"
cp -a "$WP_STAGE/usr/share/wayland-protocols" "$WP_SDK/usr/share/"
[[ -d "$WP_STAGE/usr/include/wayland-protocols" ]] &&
  cp -a "$WP_STAGE/usr/include" "$WP_SDK/usr/"
WP_PC="$WP_STAGE/usr/share/pkgconfig/wayland-protocols.pc"
[[ -f "$WP_PC" ]] || WP_PC="$(find "$WP_STAGE/usr" -name wayland-protocols.pc -print -quit)"
[[ -f "$WP_PC" ]] || die "wayland-protocols.pc was not installed"
cp -a "$WP_PC" "$WP_SDK/usr/share/pkgconfig/wayland-protocols.pc"
sed -i "s|^prefix=/usr$|prefix=$WP_SDK/usr|" "$WP_SDK/usr/share/pkgconfig/wayland-protocols.pc"
WP_PC_DIR="$WP_SDK/usr/share/pkgconfig"

# --- libva (DRM only) ---------------------------------------------------------
LIBVA_SRC="$ROOT/libva-src-$LIBVA_VERSION"
LIBVA_BUILD="$ROOT/libva-build-$LIBVA_VERSION"
LIBVA_STAGE="$ROOT/libva-stage-$LIBVA_VERSION"
clone_tag https://github.com/intel/libva.git "$LIBVA_VERSION" "$LIBVA_SRC"
log "building libva $LIBVA_VERSION"
rm -rf -- "$LIBVA_BUILD" "$LIBVA_STAGE"
PKG_CONFIG_PATH="$LIBDRM_SDK/usr/lib64/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" \
  meson setup "$LIBVA_BUILD" "$LIBVA_SRC" \
  --prefix=/usr --libdir=lib64 --buildtype=release --wrap-mode=nodownload \
  -Ddisable_drm=false -Dwith_x11=no -Dwith_glx=no -Dwith_wayland=no -Dwith_win32=no \
  -Denable_docs=false
"$NINJA_BIN" -C "$LIBVA_BUILD" -j"$JOBS"
DESTDIR="$LIBVA_STAGE" meson install -C "$LIBVA_BUILD"
LIBVA_PAYLOAD="$ROOT/libva-payload-$LIBVA_VERSION"
rm -rf -- "$LIBVA_PAYLOAD"
mkdir -p "$LIBVA_PAYLOAD/usr/lib64" "$LIBVA_PAYLOAD/usr/share/tmos"
for library in libva.so.2 libva-drm.so.2; do
  compgen -G "$LIBVA_STAGE/usr/lib64/$library*" >/dev/null || die "libva build is missing $library"
  for item in "$LIBVA_STAGE/usr/lib64/$library"*; do
    [[ -e $item || -L $item ]] && cp -a -- "$item" "$LIBVA_PAYLOAD/usr/lib64/"
  done
done
printf '{"version":"%s","tag":"%s","commit":"%s","drm":true,"x11":false,"glx":false,"wayland":false,"fingerprint":"github-actions"}\n' \
  "$LIBVA_VERSION" "$LIBVA_VERSION" "$LIBVA_COMMIT" >"$LIBVA_PAYLOAD/usr/share/tmos/libva-build-manifest.json"
for library in "$LIBDRM_PAYLOAD/usr/lib64"/libdrm*.so*; do
  [[ -e $library || -L $library ]] || continue
  cp -a -- "$library" "$LIBVA_PAYLOAD/usr/lib64/"
done
LIBVA_SDK="$ROOT/libva-sdk-$LIBVA_VERSION"
rm -rf -- "$LIBVA_SDK"
mkdir -p "$LIBVA_SDK/usr/include" "$LIBVA_SDK/usr/lib64/pkgconfig"
cp -a "$LIBVA_STAGE/usr/include/va" "$LIBVA_SDK/usr/include/"
cp -a "$LIBVA_STAGE/usr/lib64/libva.so"* "$LIBVA_SDK/usr/lib64/"
cp -a "$LIBVA_STAGE/usr/lib64/libva-drm.so"* "$LIBVA_SDK/usr/lib64/"
for pc in libva.pc libva-drm.pc; do
  cp -a "$LIBVA_STAGE/usr/lib64/pkgconfig/$pc" "$LIBVA_SDK/usr/lib64/pkgconfig/$pc"
  sed -i "s|^prefix=/usr$|prefix=$LIBVA_SDK/usr|" "$LIBVA_SDK/usr/lib64/pkgconfig/$pc"
done

# --- FFmpeg (n9.1, VA-API H.264 + AAC + flv) ----------------------------------
FFMPEG_SRC="$ROOT/ffmpeg-src-$FFMPEG_TAG"
FFMPEG_PAYLOAD="$ROOT/ffmpeg-payload-$FFMPEG_TAG"
clone_tag https://github.com/FFmpeg/FFmpeg.git "$FFMPEG_TAG" "$FFMPEG_SRC"
log "building FFmpeg $FFMPEG_TAG"
rm -rf -- "$FFMPEG_PAYLOAD"
mkdir -p "$FFMPEG_PAYLOAD"
FFMPEG_CONFIG=(
  --prefix=/usr --libdir=/usr/lib64 --shlibdir=/usr/lib64
  --disable-static --enable-shared --disable-debug --disable-doc --disable-autodetect
  --enable-gpl --enable-version3 --enable-openssl --enable-libdrm --enable-vaapi
  --enable-decoder=h264 --enable-hwaccel=h264_vaapi --enable-sdl2
  --enable-libfreetype --enable-libharfbuzz --enable-zlib --enable-libmp3lame
)
(
  cd "$FFMPEG_SRC"
  PKG_CONFIG_PATH="$LIBVA_SDK/usr/lib64/pkgconfig:$LIBDRM_SDK/usr/lib64/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" \
    ./configure "${FFMPEG_CONFIG[@]}"
  make -j"$JOBS"
  make DESTDIR="$FFMPEG_PAYLOAD" install
)
FFMPEG_SDK="$ROOT/ffmpeg-sdk-$FFMPEG_TAG"
rm -rf -- "$FFMPEG_SDK"
mkdir -p "$FFMPEG_SDK/usr/include" "$FFMPEG_SDK/usr/lib64/pkgconfig"
cp -a "$FFMPEG_PAYLOAD/usr/include/." "$FFMPEG_SDK/usr/include/"
cp -a "$FFMPEG_PAYLOAD/usr/lib64/pkgconfig/." "$FFMPEG_SDK/usr/lib64/pkgconfig/"
find "$FFMPEG_PAYLOAD/usr/lib64" -maxdepth 1 \( -type f -o -type l \) -name '*.so*' \
  -exec cp -a -t "$FFMPEG_SDK/usr/lib64/" -- {} +
printf 'FFmpeg tag: %s\nFFmpeg commit: %s\nlibva: %s\nlibva commit: %s\n' \
  "$FFMPEG_TAG" "$FFMPEG_COMMIT" "$LIBVA_VERSION" "$LIBVA_COMMIT" >"$FFMPEG_SDK/VERSION"
rm -rf -- "$FFMPEG_PAYLOAD/usr/include" "$FFMPEG_PAYLOAD/usr/lib64/pkgconfig" \
  "$FFMPEG_PAYLOAD/usr/share/ffmpeg" "$FFMPEG_PAYLOAD/usr/share/man" "$FFMPEG_PAYLOAD/usr/share/doc/ffmpeg"

# --- Mesa 26.3.2 (AMD-only: radeonsi + RADV) ----------------------------------
MESA_SRC="$ROOT/mesa-src-$MESA_TAG"
MESA_BUILD="$ROOT/mesa-build-$MESA_TAG"
MESA_STAGE="$ROOT/mesa-stage-$MESA_TAG"
clone_tag https://gitlab.freedesktop.org/mesa/mesa.git "$MESA_TAG" "$MESA_SRC"
log "building AMD-only Mesa $MESA_TAG"
rm -rf -- "$MESA_BUILD" "$MESA_STAGE"
MESA_OPTIONS=(
  -Dgallium-drivers=radeonsi -Dvulkan-drivers=amd -Dvideo-codecs=all
  -Dplatforms=wayland,x11 -Dglx=dri -Degl=enabled -Dglvnd=enabled -Dgbm=enabled
  -Dgles1=enabled -Dgles2=enabled -Dshared-glapi=enabled -Dgallium-va=enabled
  -Dllvm=enabled -Dbuild-tests=false '-Dtools=[]'
)
if grep -Eq "['\"]gallium-rusticl['\"]" "$MESA_SRC/meson.options" 2>/dev/null; then
  MESA_OPTIONS+=(-Dgallium-rusticl=false)
fi
PKG_CONFIG_PATH="$LIBDRM_SDK/usr/lib64/pkgconfig:$WP_PC_DIR${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}" \
  meson setup "$MESA_BUILD" "$MESA_SRC" \
  --prefix=/usr --libdir=lib64 --buildtype=release --wrap-mode=nodownload \
  "${MESA_OPTIONS[@]}"
"$NINJA_BIN" -C "$MESA_BUILD" -j"$JOBS"
DESTDIR="$MESA_STAGE" meson install -C "$MESA_BUILD"
printf 'tag=%s\ncommit=%s\n' "$MESA_TAG" "$MESA_COMMIT" >"$ROOT/configuration.txt"

# --- stage the app runtime using the same layout as the local builder --------
export TMOS_FFMPEG_SDK_ROOT="$FFMPEG_SDK"
export TMOS_FFMPEG_BIN_DIR="$FFMPEG_PAYLOAD/usr/bin"
export TMOS_LIBVA_LIB_DIR="$LIBVA_PAYLOAD/usr/lib64"
export TMOS_MESA_STAGE="$MESA_STAGE/usr"
export TMOS_MESA_TAG="$MESA_TAG"
env -u TMOS_MEDIA_RUNTIME_SOURCE "$SCRIPT_DIR/stage-bundled-media.sh" "$OUT"
printf 'Built bundled media runtime: %s\n' "$OUT" >&2
