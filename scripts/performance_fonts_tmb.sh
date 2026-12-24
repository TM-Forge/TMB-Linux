#!/usr/bin/env bash
# Lock local transport security and keep New Tab offline.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB PERFORMANCE FONTS' "$0" "$@"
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
root="$(cd "$(dirname "$0")/.." && pwd)"
prefs="$src/chrome/browser/prefs/chrome_command_line_pref_store.cc"
sed_changed "$prefs" 's/SetValue("network_prediction_options",/SetValue("net.network_prediction_options",/'
# Replace every earlier performance/font block with one canonical block. Old
# trees have up to three variants (Noto-only, Kanit+Noto, and the canonical
# Kanit+JetBrains block); rewriting the whole region keeps incremental builds
# duplicate-free and always includes the CPU override.
python3 - "$prefs" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
markers = [
    '  // TMB locked balanced performance and Noto font families.',
    '  // TMB locked balanced performance and Kanit app fonts and Noto mono/CJK fallbacks.',
    '  // TMB locked balanced performance with Kanit text and JetBrains Mono code.',
]
block = '''  // TMB locked balanced performance with Kanit text and JetBrains Mono code.
  SetValue("cpu_performance_tier_override", base::Value(-1), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  SetValue("performance_tuning.high_efficiency_mode.state", base::Value(2), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  SetValue("performance_tuning.high_efficiency_mode.aggressiveness", base::Value(1), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  SetValue("performance_tuning.intervention_notification.enabled", base::Value(false), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  SetValue("performance_tuning.discard_ring_treatment.enabled", base::Value(false), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  SetValue("performance_tuning.tab_freezing.enabled", base::Value(true), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  for (const char* script : prefs::kWebKitScriptsForFontFamilyMaps) {
    for (const char* kind : {"standard", "sansserif", "serif", "fixed", "cursive", "fantasy", "math"}) {
      const std::string type(kind);
      std::string family = type == "fixed" ? "JetBrains Mono" : "Kanit";
      // Thai stays on Kanit even for fixed-width runs; JetBrains Mono has no
      // Thai glyphs and would fall back to Kanit anyway.
      if (std::string(script) == "Thai") family = "Kanit";
      // Chinese scripts use the minimal CJK fallback family (Simplified ->
      // SC, Traditional -> TC); Kanit has no Han glyphs.
      if (std::string(script) == "Hans") family = "Noto Sans SC";
      if (std::string(script) == "Hant") family = "Noto Sans TC";
      SetValue("webkit.webprefs.fonts." + type + "." + script,
               base::Value(family), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
    }
  }
'''
for marker in markers:
    while True:
        start = text.find(marker)
        if start < 0:
            break
        loop = text.find('for (const char* script', start)
        tail = '\n  }\n'
        end = text.find(tail, loop if loop >= 0 else start)
        if end < 0:
            end = text.find('\n', start)
        else:
            end += len(tail)
        text = text[:start] + text[end:]
for anchor in (
        '  // TMB routes transport security through its own network policy.\n',
        '  // TMB locked strict local transport security.\n',
        '  // TMB locked local privacy and removed-feature preferences.\n'):
    position = text.find(anchor)
    if position >= 0:
        text = text[:position] + block + '\n' + text[position:]
        break
else:
    raise SystemExit('TMB font preference anchor missing')
open(path, 'w').write(text)
PY
# Reuse the structural removal for the Performance category and its menu item.
sed 's/for section in appearance onStartup languages system; do/for section in performance; do/' "$root/scripts/audit_settings_tmb.sh" > "$work/remove_performance"
bash "$work/remove_performance" "$src"
security="$src/chrome/browser/ui/views/page_info/page_info_security_content_view.cc"
if ! grep -Fq 'certificate_button_->SetVisible(false);' "$security"; then
  sed_changed "$security" '/    certificate_button_->SetTooltipText(tooltip);/a\    certificate_button_->SetVisible(false);'
fi
caption="$src/components/live_caption/caption_util.cc"
sed_changed "$caption" '/^bool IsLiveCaptionFeatureSupported() {$/,/^}/c\bool IsLiveCaptionFeatureSupported() {\n  return false;  // TMB removes Live Caption and its settings footer.\n}'
# Remove resting pill/square backgrounds from address-bar action icons.
for rel in chrome/browser/ui/views/page_action/page_action_view.cc chrome/browser/ui/views/location_bar/icon_label_bubble_view.cc; do
  file="$src/$rel"
  sed_changed "$file" 's/const bool painted_on_solid_background = PaintedOnSolidBackground();/const bool painted_on_solid_background = false; \/\/ TMB transparent action icon./'
done
# Hover uses the same contrasting text/icon palette as keyboard selection.
result="$src/chrome/browser/ui/views/omnibox/omnibox_result_view.cc"
sed_changed "$result" 's/return IsMouseHovered() ? OmniboxPartState::HOVERED/return IsMouseHovered() ? OmniboxPartState::SELECTED/'
colors="$src/chrome/browser/ui/color/omnibox_color_mixer.cc"
if ! grep -Fq 'TMB readable selected and hovered suggestion text.' "$colors"; then
awk '
  /^void AddOmniboxColorMixer\(/ {inside=1}
  inside && /^}/ {
    print "  // TMB readable selected and hovered suggestion text.";
    print "  for (auto id : {kColorOmniboxResultsTextSelected, kColorOmniboxResultsUrlSelected,";
    print "                  kColorOmniboxResultsTextDimmedSelected, kColorOmniboxResultsTextSecondarySelected,";
    print "                  kColorOmniboxResultsTextPositiveSelected, kColorOmniboxResultsTextNegativeSelected,";
    print "                  kColorOmniboxResultsIconSelected}) {";
    print "    mixer[id] = {SkColorSetRGB(0x18, 0x19, 0x1C)};";
    print "  }";
    inside=0;
  }
  {print}
' "$colors" > "$work/edit"
copy_changed "$work/edit" "$colors"
fi
native="$src/ui/gfx/platform_font_skia.cc"
sed_changed "$native" '/^  family = "Noto Sans";  \/\/ TMB UI font\.$/d'
if ! grep -Fq 'family = "Kanit";  // TMB UI font.' "$native"; then
  sed_changed "$native" '/^  bool success = false;$/i\  family = "Kanit";  // TMB UI font.'
fi
webui="$src/ui/base/webui/web_ui_util.cc"
sed_changed "$webui" '/^std::string GetFontFamilyMd() {$/,/^}/c\std::string GetFontFamilyMd() {\n  return GetFontFamily();\n}' '/^std::string GetFontFamily() {$/,/^}/c\std::string GetFontFamily() {\n  return "Kanit, sans-serif";\n}'
printf 'TMB performance, Kanit/JetBrains Mono defaults, removed buttons and hover contrast applied.\n'
