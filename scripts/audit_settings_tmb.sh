#!/usr/bin/env bash
# Remove requested Settings templates and disable search explicitly at runtime.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB AUDIT SETTINGS' "$0" "$@"
fi
src="$1"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
sed_changed() {
  local file="$1"; shift
  local expression
  local -a expressions=()
  for expression in "$@"; do expressions+=(-e "$expression"); done
  sed "${expressions[@]}" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
rewrite() {
  local file="$1" anchor="$2" marker="$3" body="$4"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v body="$body" '
    !done && !skip && index($0,anchor) {
      while((getline line<body)>0) print line;
      close(body); skip=1; next;
    }
    skip && $0=="}" {skip=0; done=1; next}
    skip {next}
    {print}
    END {if(!done || skip) exit 3}
  ' "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
main="$src/chrome/browser/resources/settings/settings_main/settings_main.html.ts"
menu="$src/chrome/browser/resources/settings/settings_menu/settings_menu.html.ts"
python3 - "$main" "$menu" <<'PY'
import re
import sys
from pathlib import Path

main = Path(sys.argv[1])
menu = Path(sys.argv[2])
text = main.read_text()
for section in ('appearance', 'onStartup', 'languages', 'system'):
    pattern = re.compile(
        r'\n  \$\{[^`]*?pageVisibility_\?\.' + section +
        r'[^`]*?\?\s*html`\n.*?\n  ` : \'\'\}', re.S)
    if f'pageVisibility_?.{section}' not in text:
        continue
    text, count = pattern.subn('', text, count=1)
    if count != 1:
        raise SystemExit(f'error: Settings main section not found: {section}')
main.write_text(text)

menu_text = menu.read_text()
for section in ('appearance', 'onStartup', 'languages', 'system'):
    if f'id="{section}"' not in menu_text:
        continue
    pattern = re.compile(
        r'[ \t]*<a\b[^>]*\bid="' + section + r'"[^>]*>.*?</a>\n?', re.S)
    menu_text, count = pattern.subn('', menu_text, count=1)
    if count != 1:
        raise SystemExit(f'error: Settings menu link not found: {section}')
menu.write_text(menu_text)
PY
ui="$src/chrome/browser/resources/settings/settings_ui/settings_ui.ts"
if ! grep -Fq 'TMB disables Settings search on the actual toolbar instance.' "$ui"; then
  sed_changed "$ui" '/    super.ready();/a\    // TMB disables Settings search on the actual toolbar instance.\n    this.$.toolbar.showSearch = false;\n    this.$.toolbar.autofocus = false;'
fi
printf 'TMB requested Settings templates/menu links removed; runtime Settings search disabled.\n'
