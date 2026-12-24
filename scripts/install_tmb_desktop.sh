#!/usr/bin/env bash
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB INSTALL TMB DESKTOP' "$0" "$@"
fi
root="$(cd "$(dirname "$0")/.." && pwd)"
dist="${1:-${TMOS_APP_WORK_ROOT:-$root/../../work/apps}/TMA/browser}"
data="${XDG_DATA_HOME:-$HOME/.local/share}"
version=$(cat "$root/APP_VERSION")
mkdir -p "$dist"
cp "$root/assets/tmb/icons/tmb-mark.svg" "$dist/tmb.svg"
chmod 644 "$dist/tmb.svg"
cat > "$dist/TMB.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=TMB
GenericName=Web Browser
Comment=Time Mini Browser
Exec=/opt/tmos/apps/tmb/tmb %U
Icon=tmb
Terminal=false
Categories=Network;WebBrowser;
StartupNotify=true
StartupWMClass=TMB
MimeType=text/html;x-scheme-handler/http;x-scheme-handler/https;
X-TMOS-Version=$version
EOF
if [[ "${2:-}" == "--stage-only" ]]; then exit 0; fi
mkdir -p "$data/applications" "$data/icons/hicolor/scalable/apps"
cp "$root/assets/tmb/icons/tmb-mark.svg" "$data/icons/hicolor/scalable/apps/tmb.svg"
chmod 644 "$dist/TMB.desktop" "$data/icons/hicolor/scalable/apps/tmb.svg"
cp "$dist/TMB.desktop" "$data/applications/TMB.desktop"
# A developer's explicitly installed launcher uses that runtime's location.
# The bundled desktop entry keeps the final TMOS installation path.
sed -i "s|^Exec=.*|Exec=\"$dist/tmb\" %U|" "$data/applications/TMB.desktop"
command -v update-desktop-database >/dev/null && update-desktop-database "$data/applications" || true
command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -f -t "$data/icons/hicolor" >/dev/null 2>&1 || true
printf 'Installed %s/applications/TMB.desktop\n' "$data"
