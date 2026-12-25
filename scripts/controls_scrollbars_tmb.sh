#!/usr/bin/env bash
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB CONTROLS SCROLLBARS' "$0" "$@"
fi
src="${1:?usage: controls_scrollbars_tmb.sh chromium-src}"
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
edit() {
  local file="$1"; shift
  sed "$@" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}

# Keep the row hovered while the pointer crosses its child controls. Native
# row exit notifications still clear hover when leaving the row or surface.
result="$src/chrome/browser/ui/views/omnibox/omnibox_result_view.cc"
edit "$result" -e '/^void OmniboxResultView::UpdateMouseHoverFromEvent(/,/^}/c\void OmniboxResultView::UpdateMouseHoverFromEvent(\n    const ui::MouseEvent\& event) {\n  if (event.type() == ui::EventType::kMouseEntered) {\n    tmb_mouse_hovered_ = true;\n  } else if (event.target() == this) {\n    tmb_mouse_hovered_ = false;\n  } else {\n    return;  // Child exit is followed by another child or the real row exit.\n  }\n  UpdateHoverState();\n}'
if ! grep -Fq 'TMB requests actual row exits for descendant mouse handlers.' "$result"; then
  edit "$result" -e '/  mouse_enter_exit_handler_.ObserveMouseEnterExitOn(this);/i\  // TMB requests actual row exits for descendant mouse handlers.\n  SetNotifyEnterExitOnChild(true);'
fi
edit "$result" -e 's/  tmb_mouse_hovered_ = false;  \/\/ Reused rows start without stale pointer hover./  if (match.destination_url != match_.destination_url || match.type != match_.type)\n    tmb_mouse_hovered_ = false;  \/\/ Clear hover only when the result changes./'

# Hover tokens already contain alpha in upstream Views. Opaque replacements
# covered foregrounds. Use translucent overlays and a dark prominent label.
colors="$src/chrome/browser/ui/color/chrome_color_mixers.cc"
for id in ui::kColorSysStateHover ui::kColorSysStateHoverOnProminent ui::kColorSysStateHoverOnSubtle; do
  edit "$colors" -e "s/tmb\\[$id\\] = {orange};/tmb[$id] = {SkColorSetARGB(0x24, 0xFF, 0x78, 0x18)};/"
done
button="$src/ui/views/controls/button/md_text_button.cc"
if ! grep -Fq 'TMB prominent buttons keep contrasting labels in every enabled state.' "$button"; then
  edit "$button" -e '/^void MdTextButton::UpdateTextColor() {/a\  // TMB prominent buttons keep contrasting labels in every enabled state.\n  if (style_ == ui::ButtonStyle::kProminent \&\& GetState() != STATE_DISABLED) {\n    const auto colors = explicitly_set_colors();\n    LabelButton::SetEnabledTextColors(ui::kColorButtonForegroundProminent);\n    set_explicitly_set_colors(colors);\n    return;\n  }'
fi
toggle="$src/ui/views/controls/button/toggle_button.cc"
edit "$toggle" -e 's/thumb_size, thumb_size.height() \/ 2,/thumb_size, 0,/'

# Compact native scrollbars without arrow buttons, for both Aura and Fluent
# paint/compositor paths. Keep thumb and track thickness equal and preserve
# CSS-authored scrollbar colors.
base="$src/ui/native_theme/native_theme_base.cc"
edit "$base" \
  -e 's/return gfx::Size(15, 14);/return gfx::Size(8, 0);/' \
  -e 's/return gfx::Size(12, 0);/return gfx::Size(8, 0);/'
if ! grep -Fq 'TMB default scrollbar colors preserve authored CSS overrides.' "$base"; then
  edit "$base" -e '/SkColor NativeThemeBase::GetScrollbarThumbColor(/,/const ScrollbarThumbExtraParams\& extra_params) const {/ { /const ScrollbarThumbExtraParams\& extra_params) const {/a\  // TMB default scrollbar colors preserve authored CSS overrides.\n  if (!extra_params.thumb_color.has_value() \&\& !extra_params.track_color.has_value()) {\n    return state == kHovered || state == kPressed\n        ? SkColorSetRGB(0xFF, 0x78, 0x18) : SkColorSetRGB(0x92, 0x95, 0x9E);\n  }
  }'
fi
aura="$src/ui/native_theme/native_theme_aura.cc"
# Remove the native thumb's empty border, including its end padding.
edit "$aura" -e '/^gfx::Insets NativeThemeAura::GetScrollbarSolidColorThumbInsets(/,/^}/c\gfx::Insets NativeThemeAura::GetScrollbarSolidColorThumbInsets(\n    Part) const {\n  return {};  // TMB: the thumb fills its track without padding.\n}'

edit "$aura" -e '/^gfx::Size NativeThemeAura::GetVerticalScrollbarButtonSize() const {$/,/^}/c\gfx::Size NativeThemeAura::GetVerticalScrollbarButtonSize() const {\n  return gfx::Size(8, 0);\n}' \
  -e 's/      kThumbPadding);/      0);/' \
  -e 's/GetControlColor(kScrollbarTrack, {}, {}, color_provider)))/SkColorSetRGB(0x20, 0x21, 0x26)))/g'
fluent="$src/ui/native_theme/native_theme_fluent.cc"
edit "$fluent" -e '/^int NativeThemeFluent::GetPaintedScrollbarTrackInset() const {$/,/^}/c\int NativeThemeFluent::GetPaintedScrollbarTrackInset() const {\n  return 0;  // TMB: no margin around the painted track.\n}'

edit "$fluent" -e 's/constexpr int kScrollbarPartsRadius = 999;/constexpr int kScrollbarPartsRadius = 0;/' \
  -e 's/return gfx::Size(kScrollbarThickness, kScrollbarButtonSideLength);/return gfx::Size(kScrollbarThickness, 0);/'
fluent_header="$src/ui/native_theme/native_theme_fluent.h"
edit "$fluent_header" \
  -e 's/static constexpr int kScrollbarThickness = 15;/static constexpr int kScrollbarThickness = 8;/'
edit "$fluent" -e 's/return gfx::Size(9, 17);/return gfx::Size(8, 17);/'
scroll="$src/third_party/blink/renderer/core/scroll/scrollbar_theme_aura.cc"
edit "$scroll" -e '/^bool ScrollbarThemeAura::HasScrollbarButtons(/,/^}/c\bool ScrollbarThemeAura::HasScrollbarButtons(\n    ScrollbarOrientation) const {\n  return false;  // TMB default scrollbars have no arrow buttons.\n}'
edit "$src/third_party/blink/renderer/core/scroll/scrollbar_theme_fluent.cc" \
  -e '/^gfx::Size ScrollbarThemeFluent::ButtonSize(const Scrollbar\& scrollbar) const {$/,/^}/c\gfx::Size ScrollbarThemeFluent::ButtonSize(const Scrollbar\&) const {\n  return {};\n}'
compositor="$src/cc/layers/painted_scrollbar_layer_impl.cc"
edit "$compositor" -e '/      const int rounded_corner_radius =$/,+3c\      const int rounded_corner_radius = 0;'

# A track click jumps the thumb to the clicked position instead of starting a
# page-scroll repeater. This covers both the vertical and horizontal axes.
scrollbar="$src/ui/views/controls/scrollbar/scroll_bar.cc"
if ! grep -Fq 'TMB track clicks jump to the clicked position.' "$scrollbar"; then
  cat > "$work/scrollbar_press" <<'CPP'
void ScrollBar::ProcessPressEvent(const ui::LocatedEvent& event) {
  // TMB track clicks jump to the clicked position.
  const int position = GetOrientation() == Orientation::kHorizontal
                           ? GetMirroredXInView(event.x())
                           : event.y();
  ScrollToThumbPosition(position, true);
}
CPP
  awk -v snippet="$work/scrollbar_press" '
    !skip && index($0, "void ScrollBar::ProcessPressEvent(const ui::LocatedEvent& event) {") == 1 {
      while ((getline line < snippet) > 0) print line
      close(snippet)
      skip=1; next
    }
    skip && /^}/ { skip=0; next }
    skip { next }
    { print }
  ' "$scrollbar" > "$work/edit"
  cp "$work/edit" "$scrollbar"
fi

flags="$src/components/webui/flags/resources"
sed '/^\/\* TMB flags page theme\. \*\//,$d' "$flags/app.css" > "$work/app.css"
cat "$root/assets/tmb/flags_theme.css" >> "$work/app.css"
copy_changed "$work/app.css" "$flags/app.css"
sed '/^\/\* TMB flag experiment controls\. \*\//,$d' "$flags/experiment.css" > "$work/experiment.css"
cat "$root/assets/tmb/flags_experiment_theme.css" >> "$work/experiment.css"
copy_changed "$work/experiment.css" "$flags/experiment.css"
main="$src/chrome/browser/resources/settings/settings_main/settings_main.html.ts"
# Migrate the old always-visible block, or refresh the dedicated page views.
awk -v body="$root/assets/tmb/settings_pages.html" '
  /<!-- TMB internal page directory\. -->/ { legacy=1; next }
  legacy && /<cr-view-manager id="switcher"/ { legacy=0 }
  legacy { next }
  /<!-- TMB dedicated settings pages\. -->/ { dedicated=1; next }
  dedicated && /<!-- End TMB dedicated settings pages\. -->/ { dedicated=0; next }
  dedicated { next }
  /<\/cr-view-manager>/ {
    while ((getline line < body) > 0) print line;
    close(body); inserted++;
  }
  { print }
  END { if (legacy || dedicated || inserted != 1) exit 3 }
' "$main" > "$work/edit"
copy_changed "$work/edit" "$main"
printf 'TMB controls, flags theme and dedicated Settings pages applied.\n'
