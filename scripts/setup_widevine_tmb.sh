#!/usr/bin/env bash
# Use an installed Widevine CDM, or extract the official Chrome Linux package.
set -euo pipefail
TMOS_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TMOS_REPO_ROOT="$(cd -- "$TMOS_SCRIPT_DIR/.." && pwd)"
source "$TMOS_SCRIPT_DIR/tma_ui.sh"
tma_ui_bootstrap 'TMB WIDEVINE SETUP' "$TMOS_REPO_ROOT" "$TMOS_REPO_ROOT/tmb-widevine.log" "$0" "$@"
tma_ui_begin 'TMB WIDEVINE SETUP'
tma_plan_singleton "action-${BASHPID}-tmb-widevine-setup" 'TMB WIDEVINE SETUP'
src="$1"
dest="$src/third_party/widevine/cdm/linux/x64"
[[ "$(uname -m)" == x86_64 ]] || { printf 'Widevine setup currently requires Linux x86_64.\n' >&2; exit 1; }
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2.tmp.$$"; mv -fT "$2.tmp.$$" "$2"; fi; }
valid_dir() {
  [[ -f "$1/manifest.json" ]] &&
    [[ -f "$1/libwidevinecdm.so" || -f "$1/_platform_specific/linux_x64/libwidevinecdm.so" ]]
}
found=""
for directory in "${TMB_WIDEVINE_DIR:-}" "$dest" \
    /opt/google/chrome/WidevineCdm /opt/brave.com/brave/WidevineCdm; do
  [[ -n "$directory" ]] || continue
  if valid_dir "$directory"; then found="$directory"; break; fi
done
if [[ -z "$found" ]]; then
  while IFS= read -r library; do
    directory="${library%/_platform_specific/linux_x64/libwidevinecdm.so}"
    if valid_dir "$directory"; then found="$directory"; break; fi
  done < <(find "$HOME/.config/BraveSoftware" "$HOME/.config/google-chrome" \
      -path '*/_platform_specific/linux_x64/libwidevinecdm.so' -type f -print 2>/dev/null | sort -Vr)
fi
work=""
trap 'if [[ -n "$work" ]]; then rm -rf "$work"; fi' EXIT
if [[ -z "$found" ]]; then
  for command in curl ar tar xz; do command -v "$command" >/dev/null || { printf 'Widevine setup requires %s.\n' "$command" >&2; exit 1; }; done
  work="$(mktemp -d)"
  printf 'Widevine: extracting CDM from the official Chrome Linux package.\n'
  curl --fail --location --proto '=https' --tlsv1.2 --retry 3 \
    --output "$work/chrome.deb" \
    https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
  member="$(ar t "$work/chrome.deb" | sed -n '/^data\.tar/p' | head -n 1)"
  case "$member" in
    data.tar.xz) ar p "$work/chrome.deb" "$member" | tar -xJ -C "$work" ./opt/google/chrome/WidevineCdm ;;
    data.tar.zst) ar p "$work/chrome.deb" "$member" | tar --zstd -x -C "$work" ./opt/google/chrome/WidevineCdm ;;
    data.tar.gz) ar p "$work/chrome.deb" "$member" | tar -xz -C "$work" ./opt/google/chrome/WidevineCdm ;;
    *) printf 'Unsupported Chrome package data archive: %s\n' "$member" >&2; exit 1 ;;
  esac
  found="$work/opt/google/chrome/WidevineCdm"
  valid_dir "$found" || { printf 'Official package contains no usable Widevine CDM.\n' >&2; exit 1; }
fi
mkdir -p "$dest"
copy_changed "$found/manifest.json" "$dest/manifest.json"
if [[ -f "$found/libwidevinecdm.so" ]]; then library="$found/libwidevinecdm.so";
else library="$found/_platform_specific/linux_x64/libwidevinecdm.so"; fi
copy_changed "$library" "$dest/libwidevinecdm.so"
chmod 644 "$dest/manifest.json" "$dest/libwidevinecdm.so"
# //chrome on Linux can compile without depending on GN's CDM copy targets.
# Always stage the runtime layout explicitly so bundled-CDM registration finds it.
out="${2:-$src/out/TMB}"
platform_out="$out/WidevineCdm/_platform_specific/linux_x64"
mkdir -p "$platform_out"
copy_changed "$dest/libwidevinecdm.so" "$platform_out/libwidevinecdm.so"
copy_changed "$dest/manifest.json" "$out/WidevineCdm/manifest.json"
find "$out/WidevineCdm" -type d -exec chmod 755 {} +
find "$out/WidevineCdm" -type f -exec chmod 644 {} +
printf 'Widevine: prepared %s\n' "$dest"
