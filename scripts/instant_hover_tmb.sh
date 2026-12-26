#!/usr/bin/env bash
# Make hovered button colors change immediately without hover animations.
set -euo pipefail
root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$root/scripts/tma_ui.sh"
if [[ -f "$root/scripts/tma_ui.sh" ]]; then
  tma_ui_optional 'TMB INSTANT HOVER' "$0" "$@"
fi
src="${1:?usage: instant_hover_tmb.sh chromium-src}"

python3 - "$src" <<'PY'
import sys
from pathlib import Path

src = Path(sys.argv[1])

def patch(rel, replacements):
    path = src / rel
    text = path.read_text()
    updated = text
    for old, new in replacements:
        if old in updated:
            updated = updated.replace(old, new, 1)
    if updated != text:
        path.write_text(updated)

# Buttons: jump straight to hovered/not-hovered instead of fading icons/colors.
patch('ui/views/controls/button/button.cc', [(
"""  if (animate_on_state_change_) {
    if ((state_ == STATE_HOVERED) && (state == STATE_NORMAL)) {
      // For HOVERED -> NORMAL, animate from hovered (1) to not hovered (0).
      hover_animation_.Hide();
    } else if (state != STATE_HOVERED) {
      // For HOVERED -> PRESSED/DISABLED, or any transition not involving
      // HOVERED at all, simply set the state to not hovered (0).
      hover_animation_.Reset();
    } else if (state_ == STATE_NORMAL) {
      // For NORMAL -> HOVERED, animate from not hovered (0) to hovered (1).
      hover_animation_.Show();
    } else {
      // For PRESSED/DISABLED -> HOVERED, simply set the state to hovered (1).
      hover_animation_.Reset(1);
    }
  }""",
"""  if (animate_on_state_change_) {
    // TMB: hover colors change immediately without animation.
    hover_animation_.Reset(state == STATE_HOVERED ? 1.0 : 0.0);
  }"""
)])

# Ink drop hover highlights (toolbar buttons, the three-dot menu button, chips).
patch('ui/views/animation/ink_drop_impl.cc', [
("constexpr auto kHighlightFadeInOnHoverChangeDuration = base::Milliseconds(250);",
 "constexpr auto kHighlightFadeInOnHoverChangeDuration = base::TimeDelta();"),
("constexpr auto kHighlightFadeOutOnHoverChangeDuration = base::Milliseconds(250);",
 "constexpr auto kHighlightFadeOutOnHoverChangeDuration = base::TimeDelta();"),
("constexpr auto kHighlightFadeInOnRippleHidingDuration = base::Milliseconds(250);",
 "constexpr auto kHighlightFadeInOnRippleHidingDuration = base::TimeDelta();"),
("constexpr auto kHighlightFadeOutOnRippleShowingDuration =\n    base::Milliseconds(120);",
 "constexpr auto kHighlightFadeOutOnRippleShowingDuration = base::TimeDelta();"),
("constexpr auto kHighlightFadeInOnRippleShowingDuration =\n    base::Milliseconds(250);",
 "constexpr auto kHighlightFadeInOnRippleShowingDuration = base::TimeDelta();"),
("constexpr auto kHighlightFadeOutOnRippleHidingDuration =\n    base::Milliseconds(120);",
 "constexpr auto kHighlightFadeOutOnRippleHidingDuration = base::TimeDelta();"),
])

# Toolbar buttons with text highlights: show/hide immediately.
patch('chrome/browser/ui/views/toolbar/toolbar_button.cc', [
(
"""  if (!parent_->GetVisible()) {
    highlight_color_animation_.Reset(1.0f);
  } else if (highlight_color_animation_.GetCurrentValue() == 0.0f ||
             highlight_color_animation_.IsClosing()) {
    highlight_color_animation_.Show();
  }
  highlight_color_ = highlight_color;
  parent_->UpdateColorsAndInsets();""",
"""  // TMB: show highlight colors immediately without a fade animation.
  highlight_color_animation_.Reset(1.0f);
  highlight_color_ = highlight_color;
  parent_->UpdateColorsAndInsets();"""
),
(
"""void ToolbarButton::HighlightColorAnimation::Hide() {
  if (!parent_->GetVisible()) {
    ClearHighlightColor();
    return;
  }
  highlight_color_animation_.Hide();
}""",
"""void ToolbarButton::HighlightColorAnimation::Hide() {
  // TMB: hide highlight colors immediately without a fade animation.
  ClearHighlightColor();
}"""
),
])

# Toggle switch hover colors are immediate too.
patch('ui/views/controls/button/toggle_button.cc', [(
"""  } else if (GetState() == STATE_HOVERED || old_state == STATE_HOVERED) {
    if (old_state == STATE_HOVERED) {
      hover_animation_.Hide();
    } else {
      hover_animation_.Show();
    }
    UpdateThumb();
  }""",
"""  } else if (GetState() == STATE_HOVERED || old_state == STATE_HOVERED) {
    // TMB: hover color changes immediately without animation.
    hover_animation_.Reset(GetState() == STATE_HOVERED ? 1.0 : 0.0);
    UpdateThumb();
  }"""
)])

# Location-bar hover border/background switches immediately.
patch('chrome/browser/ui/views/location_bar/location_bar_view.cc', [
("  hover_animation_.SetSlideDuration(base::Milliseconds(200));",
 "  // TMB: location bar hover color changes immediately.\n  hover_animation_.SetSlideDuration(base::TimeDelta());"),
])
PY
printf 'TMB instant hover colors applied (no hover animations).\n'
