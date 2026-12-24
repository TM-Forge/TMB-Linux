#!/usr/bin/env bash
# Install tmb into ~/TMWorks/tmb, replacing any previous copy.
set -euo pipefail

APP_NAME="tmb"
LAUNCHER="tmb"
SRC_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${TMWORKS_ROOT:-$HOME/TMWorks}"
DEST="$ROOT/$APP_NAME"

die() { printf 'install: %s\n' "$*" >&2; exit 1; }

[[ -d "$SRC_DIR" ]] || die "source directory not found: $SRC_DIR"
[[ "$SRC_DIR" != "/" && "$SRC_DIR" != "$HOME" ]] ||
  die "run install.sh from the extracted package folder"

mkdir -p -- "$ROOT"
TMP="$(mktemp -d "$ROOT/.${APP_NAME}.install.XXXXXX")"
cleanup() { rm -rf -- "$TMP"; }
trap cleanup EXIT

cp -a -- "$SRC_DIR/." "$TMP/"
rm -rf -- "$DEST"
mv -- "$TMP" "$DEST"
trap - EXIT

printf 'ติดตั้ง %s แล้วที่: %s\n' "$APP_NAME" "$DEST"
if [[ -x "$DEST/$LAUNCHER" ]]; then
  printf 'รันได้ด้วย: %s\n' "$DEST/$LAUNCHER"
fi
