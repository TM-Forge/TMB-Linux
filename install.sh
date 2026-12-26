#!/usr/bin/env bash
# Install tmb into ~/TMWorks/tmb, replacing any previous copy.
# Also installs the desktop entry for the current user (application menu)
# with paths pointing at the installed folder.
set -euo pipefail

APP_NAME="tmb"
LAUNCHER="tmb"
DESKTOP_NAME="TMB.desktop"
SRC_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${TMWORKS_ROOT:-$HOME/TMWorks}"
DEST="$ROOT/$APP_NAME"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
APPS_DIR="$DATA_HOME/applications"
ICON_DIR="$DATA_HOME/icons/hicolor/scalable/apps"

die() { printf 'install: %s\n' "$*" >&2; exit 1; }

TMP=""
DESKTOP_TMP=""
cleanup() {
  [[ -z "$TMP" ]] || rm -rf -- "$TMP"
  [[ -z "$DESKTOP_TMP" ]] || rm -f -- "$DESKTOP_TMP"
}
trap cleanup EXIT

[[ -d "$SRC_DIR" ]] || die "source directory not found: $SRC_DIR"
[[ "$SRC_DIR" != "/" && "$SRC_DIR" != "$HOME" ]] ||
  die "run install.sh from the extracted package folder"

mkdir -p -- "$ROOT"
TMP="$(mktemp -d "$ROOT/.${APP_NAME}.install.XXXXXX")"
cp -a -- "$SRC_DIR/." "$TMP/"
rm -rf -- "$DEST"
mv -- "$TMP" "$DEST"
TMP=""
chmod +x "$DEST/$LAUNCHER" 2>/dev/null || true

DESKTOP_SRC="$DEST/$DESKTOP_NAME"
if [[ -f "$DESKTOP_SRC" ]]; then
  mkdir -p -- "$APPS_DIR"
  ICON_VALUE="$DEST/tmb.svg"
  if [[ -f "$DEST/tmb.svg" ]]; then
    mkdir -p -- "$ICON_DIR"
    cp -f -- "$DEST/tmb.svg" "$ICON_DIR/$APP_NAME.svg"
    ICON_VALUE="$APP_NAME"
  fi
  VERSION=""
  if [[ -f "$DEST/APP_VERSION" ]]; then
    VERSION="$(tr -d '[:space:]' < "$DEST/APP_VERSION")"
  fi
  DESKTOP_FINAL="$APPS_DIR/$APP_NAME.desktop"
  DESKTOP_TMP="$(mktemp "${DESKTOP_FINAL}.XXXXXX")"
  while IFS= read -r line || [[ -n "$line" ]]; do
    case "$line" in
      Exec=*) printf 'Exec="%s" %%U\n' "$DEST/$LAUNCHER" ;;
      Icon=*) printf 'Icon=%s\n' "$ICON_VALUE" ;;
      X-TMOS-Version=*)
        if [[ -n "$VERSION" ]]; then
          printf 'X-TMOS-Version=%s\n' "$VERSION"
        else
          printf '%s\n' "$line"
        fi
        ;;
      *) printf '%s\n' "$line" ;;
    esac
  done < "$DESKTOP_SRC" > "$DESKTOP_TMP"
  chmod 644 -- "$DESKTOP_TMP"
  mv -f -- "$DESKTOP_TMP" "$DESKTOP_FINAL"
  DESKTOP_TMP=""
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
  fi
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    gtk-update-icon-cache -f -t "$DATA_HOME/icons/hicolor" >/dev/null 2>&1 || true
  fi
  printf 'ติดตั้ง desktop entry แล้วที่: %s\n' "$DESKTOP_FINAL"
fi


install_nodejs_dnf() {
  command -v dnf >/dev/null 2>&1 || {
    printf 'warning: dnf not found; install Node.js 18.17 or newer manually\n' >&2
    return 0
  }
  printf 'ติดตั้ง Node.js ล่าสุดด้วย dnf ...\n'
  local -a elev=()
  if [[ ${EUID} -ne 0 ]]; then
    if command -v sudo >/dev/null 2>&1 && [[ -t 0 ]]; then
      elev=(sudo)
    elif command -v pkexec >/dev/null 2>&1; then
      elev=(pkexec)
    elif command -v sudo >/dev/null 2>&1; then
      elev=(sudo)
    else
      printf 'warning: ต้องใช้สิทธิ์ผู้ดูแลระบบสำหรับ dnf install nodejs\n' >&2
      return 0
    fi
  fi
  if ! "${elev[@]}" dnf install -y nodejs; then
    printf 'warning: dnf install nodejs ไม่สำเร็จ; ติดตั้ง Node.js 18.17 ขึ้นไปเองแล้วรัน install.sh อีกครั้ง\n' >&2
  fi
}
if [[ "${TMWORKS_SKIP_DNF_NODE:-0}" != 1 ]]; then
  install_nodejs_dnf
fi

printf 'ติดตั้ง %s แล้วที่: %s\n' "$APP_NAME" "$DEST"
if [[ -x "$DEST/$LAUNCHER" ]]; then
  printf 'รันได้ด้วย: %s\n' "$DEST/$LAUNCHER"
fi
