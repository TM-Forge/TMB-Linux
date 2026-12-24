#!/usr/bin/env bash
# Owner: Time And Time Studio

# Stage a runnable TMB browser beside the repository. Chromium's out/ tree also
# contains compilers, test binaries and intermediate files, so copy only the
# browser runtime and its data files.

set -euo pipefail

log() { tma_log_err "$@"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/tma_ui.sh"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../../.." && pwd)"
tma_ui_bootstrap 'TMA TOOL package_tmb' "$REPO_ROOT" "$REPO_ROOT/App/TMB/package_tmb.log" "$0" "$@"
tma_ui_begin 'TMA TOOL package_tmb'
tma_plan_singleton "action-${BASHPID}-package_tmb" 'TMA TOOL package_tmb'
copy_atomic() {
  local source="$1" destination="$2"
  local temporary="$destination.tmp.$$"
  rm -f "$temporary"
  cp -a "$source" "$temporary"
  mv -fT -- "$temporary" "$destination"
}


TMB_SRC="${1:-${TMB_SRC:-$HOME/chromium-tmb/src}}"
TMB_OUT="${2:-${TMB_OUT:-$TMB_SRC/out/TMB}}"
DIST="${3:-${TMB_DIST:-${TMOS_APP_WORK_ROOT:-$PROJECT_ROOT/../../work/apps}/TMB/browser}}"

[[ -x "$TMB_OUT/chrome" ]] || die "$TMB_OUT/chrome not found; run ./build.sh browser first"

runtime_files=(
  chrome_crashpad_handler
  icudtl.dat
  snapshot_blob.bin
  v8_context_snapshot.bin
  resources.pak
  chrome_100_percent.pak
  chrome_200_percent.pak
  headless_command_resources.pak
  libEGL.so
  libGLESv2.so
  libvulkan.so.1
  libvk_swiftshader.so
  vk_swiftshader_icd.json
)
runtime_dirs=(
  locales
  resources
  angledata
)

mkdir -p "$DIST"
field_err "staging" "$DIST"

for name in "${runtime_files[@]}"; do
  [[ -e "$TMB_OUT/$name" ]] || {
    case "$name" in
      chrome|icudtl.dat|snapshot_blob.bin|v8_context_snapshot.bin|resources.pak|chrome_100_percent.pak|chrome_200_percent.pak)
        die "required runtime file missing: $TMB_OUT/$name" ;;
      *) log "  note: $name is not in $TMB_OUT; skipped" ;;
    esac
    continue
  }
  copy_atomic "$TMB_OUT/$name" "$DIST/$name"
done

rm -f "$DIST/chrome" "$DIST/tmb"
copy_atomic "$TMB_OUT/chrome" "$DIST/tmb-bin"
for name in "${runtime_dirs[@]}"; do
  [[ -d "$TMB_OUT/$name" ]] && cp -a "$TMB_OUT/$name" "$DIST/"
done
# DevTools frontend assets are never shipped.
rm -rf -- "$DIST/resources/inspector_overlay"

# Stage CDM files atomically so an already loaded library is never overwritten.
[[ -f "$TMB_OUT/WidevineCdm/_platform_specific/linux_x64/libwidevinecdm.so" ]] || \
  die "built Widevine CDM missing from $TMB_OUT/WidevineCdm"
while IFS= read -r -d '' source; do
  relative="${source#"$TMB_OUT/WidevineCdm/"}"
  destination="$DIST/WidevineCdm/$relative"
  mkdir -p "$(dirname "$destination")"
  copy_atomic "$source" "$destination"
done < <(find "$TMB_OUT/WidevineCdm" -type f -print0)
if [[ -d "$DIST/WidevineCdm" ]]; then
  find "$DIST/WidevineCdm" -type d -exec chmod 755 {} +
  find "$DIST/WidevineCdm" -type f -exec chmod 644 {} +
fi
# Remove obsolete staged component data from earlier TMB packages.
rm -rf -- "$DIST/MEIPreload" "$DIST/PrivacySandboxAttestationsPreloaded"
rm -rf -- "$DIST/extensions"
# TMB uses Kanit for UI/text and JetBrains Mono for fixed-width surfaces.
# Keep the fonts private to this app rather than installing them into GNOME.
mkdir -p "$DIST/fonts"
for weight in Regular Medium SemiBold Bold; do
  kanit_source="$PROJECT_ROOT/assets/tmb/fonts/Kanit-$weight.ttf"
  [[ -s "$kanit_source" ]] || die "Kanit font missing: $kanit_source"
  copy_atomic "$kanit_source" "$DIST/fonts/Kanit-$weight.ttf"
done
for weight in Regular Medium Bold; do
  mono_source="$PROJECT_ROOT/assets/tmb/fonts/JetBrainsMono-$weight.ttf"
  [[ -s "$mono_source" ]] || die "JetBrains Mono font missing: $mono_source"
  copy_atomic "$mono_source" "$DIST/fonts/JetBrainsMono-$weight.ttf"
done
# Embedded FFmpeg + libva + AMD-only Mesa runtime. TMB's Chromium build already
# carries its own static FFmpeg with H.264/AAC, while VA-API and Vulkan use the
# bundled libva and radeonsi/RADV from this runtime instead of system packages.
"$PROJECT_ROOT/scripts/fetch-bundled-media.sh" "$DIST/runtime"

# TMB is English-only; keep the two English locale packs and drop the rest.
if [[ -d "$DIST/locales" ]]; then
  find "$DIST/locales" -maxdepth 1 -type f \
    ! -name 'en-US.pak' ! -name 'en-US.pak.info' \
    ! -name 'en-GB.pak' ! -name 'en-GB.pak.info' -delete
fi
cat > "$DIST/fonts.conf" <<'FONTCONFIG'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <include ignore_missing="yes">/etc/fonts/fonts.conf</include>
  <dir prefix="relative">fonts</dir>
</fontconfig>
FONTCONFIG
install -m 0755 "$SCRIPT_DIR/tmb-launcher.sh" "$DIST/tmb"
install -m 0755 "$SCRIPT_DIR/tmb-open-url.sh" "$DIST/tmb-open-url"

field_err "browser" "$DIST/tmb"
field_err "binary" "$DIST/tmb-bin"
"$SCRIPT_DIR/install_tmb_desktop.sh" "$DIST" --stage-only
rm -f -- "${TMOS_APP_WORK_ROOT:-$PROJECT_ROOT/../../work/apps}/TMA/browser/tmb.svg"
field_err "total" "$(du -sh --apparent-size "$DIST" | cut -f1) in $DIST"
field_err "run it with" "$DIST/tmb"
tma_artifact "$DIST"
