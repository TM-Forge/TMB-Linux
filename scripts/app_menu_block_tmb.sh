#!/usr/bin/env bash
# Give the New tab / New window / New Incognito app-menu buttons a top margin
# and square corners (no rounded edges).
set -euo pipefail

if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
  source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
  tma_ui_optional 'TMB APP MENU BLOCKS' "$0" "$@"
fi

src="${1:?usage: app_menu_block_tmb.sh chromium-src}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }

provider="$src/chrome/browser/ui/views/chrome_layout_provider.cc"
button="$src/chrome/browser/ui/views/app_menu/app_menu_block_button.cc"
[[ -f "$provider" && -f "$button" ]] || {
  printf 'error: app menu sources missing under %s\n' "$src" >&2
  exit 1
}

if ! grep -Fq 'TMB block buttons have a top margin.' "$provider"; then
  awk '
    /case INSETS_ACTION_APP_MENU_BLOCK_MARGIN:/ {
      print
      print "      // TMB block buttons have a top margin."
      next
    }
    /return gfx::Insets::TLBR\(0, 12, 8, 12\);/ {
      sub(/TLBR\(0, 12, 8, 12\)/, "TLBR(12, 12, 8, 12)")
    }
    { print }
  ' "$provider" > "$work/edit"
  copy_changed "$work/edit" "$provider"
fi

# Convert both the stock Chromium source and an earlier rounded-top patch to
# the square version, so re-running setup on an existing checkout converges.
python3 - "$button" <<'PY'
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text()

# Remove the earlier custom top-rounded border class/namespace if present.
text = re.sub(
    r'\nnamespace \{\n\n// TMB top block buttons have rounded top corners and square bottom corners\.\n'
    r'class TmbTopRoundedBlockBorder final.*?\n\}  // namespace\n',
    '\n', text, flags=re.S)

# Force the corner radius token to zero (any margin above it stays intact).
text = re.sub(
    r'  // TMB top block buttons have rounded top corners\.\n  const int corner_radius = 12;\n',
    '  // TMB block buttons are square.\n  const int corner_radius = 0;\n', text)
text = re.sub(
    r'  const int corner_radius =\n\s*provider->GetCornerRadiusMetric\(kActionAppMenuBlockEntryCornerRadius\);\n',
    '  // TMB block buttons are square.\n  const int corner_radius = 0;\n', text)
text = re.sub(r'const int corner_radius = (?!0;)\d+;', 'const int corner_radius = 0;', text)
if 'const int corner_radius = 0;' not in text:
    raise SystemExit('error: corner radius block not found in AppMenuBlockButton')

# Stock square background; also replace the earlier top-rounded background.
text = re.sub(
    r'  // TMB top block buttons have rounded top corners only\.\n'
    r'  SetBackground\(views::CreateRoundedRectBackground\(\n'
    r'      kColorAppMenuBlockButtonBackground,\n'
    r'      gfx::RoundedCornersF\(corner_radius, corner_radius, 0, 0\), 1\)\);\n',
    '  // TMB block buttons are square.\n'
    '  SetBackground(views::CreateRoundedRectBackground(\n'
    '      kColorAppMenuBlockButtonBackground, corner_radius));\n', text)
text = re.sub(
    r'  // TMB block buttons are square\.\n'
    r'  SetBackground\(views::CreateRoundedRectBackground\(\n'
    r'      kColorAppMenuBlockButtonBackground,\n'
    r'      gfx::RoundedCornersF\([^)]*\), 1\)\);\n',
    '  // TMB block buttons are square.\n'
    '  SetBackground(views::CreateRoundedRectBackground(\n'
    '      kColorAppMenuBlockButtonBackground, corner_radius));\n', text)

# Square highlight path instead of a rounded-rect path generator.
text = re.sub(
    r'  views::InstallRoundRectHighlightPathGenerator\(this, gfx::Insets\(\),\n'
    r'\s*corner_radius\);\n',
    '  views::InstallRectHighlightPathGenerator(this);\n', text)

# Restore the stock square border if the earlier custom border was installed.
text = re.sub(
    r'  SetBorder\(std::make_unique<TmbTopRoundedBlockBorder>\(\n'
    r'      corner_radius_,\n'
    r'      is_disabled \? ui::ColorId\{ui::kColorButtonBorderDisabled\}\n'
    r'                  : ui::ColorId\{kColorAppMenuBlockButtonBorder\}\)\);\n',
    '  SetBorder(views::CreateRoundedRectBorder(\n'
    '      /*thickness=*/1, corner_radius_,\n'
    '      is_disabled ? ui::ColorId{ui::kColorButtonBorderDisabled}\n'
    '                  : ui::ColorId{kColorAppMenuBlockButtonBorder}));\n', text)

if 'TmbTopRoundedBlockBorder' in text:
    raise SystemExit('error: custom rounded border still present in AppMenuBlockButton')

path.write_text(text)
PY

printf 'TMB app-menu block buttons use top margin and square corners.\n'
