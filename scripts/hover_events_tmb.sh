#!/usr/bin/env bash
# Track omnibox hover from pointer events, not Wayland's last screen position.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB HOVER EVENTS' "$0" "$@"
fi
src="${1:?usage: hover_events_tmb.sh chromium-src}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
edit() {
  local file="$1"; shift
  sed "$@" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
dir="$src/chrome/browser/ui/views/omnibox"
handler_h="$dir/omnibox_mouse_enter_exit_handler.h"
handler_cc="$dir/omnibox_mouse_enter_exit_handler.cc"
# This helper is used only by OmniboxResultView. Preserve the event type when
# forwarding child enter/exit notifications to the owning suggestion row.
if ! grep -Fq 'namespace ui { class MouseEvent; }' "$handler_h"; then
  edit "$handler_h" -e '/^namespace views {/i\namespace ui { class MouseEvent; }'
fi
for file in "$handler_h" "$handler_cc"; do
  edit "$file" -e 's/base::RepeatingClosure enter_exit_callback/base::RepeatingCallback<void(const ui::MouseEvent\&)> enter_exit_callback/g'
done
edit "$handler_cc" -e 's/enter_exit_callback_\.Run();/enter_exit_callback_.Run(*event);/'
header="$dir/omnibox_result_view.h"
if ! grep -Fq 'bool tmb_mouse_hovered_ = false;' "$header"; then
  edit "$header" -e '/  void UpdateHoverState();/a\  // Wayland has no reliable global cursor position after a surface leave.\n  void UpdateMouseHoverFromEvent(const ui::MouseEvent\& event);\n  bool tmb_mouse_hovered_ = false;'
fi
result="$dir/omnibox_result_view.cc"
edit "$result" \
  -e 's/\&OmniboxResultView::UpdateHoverState,/\&OmniboxResultView::UpdateMouseHoverFromEvent,/' \
  -e 's/IsMouseHovered()/tmb_mouse_hovered_/g'
if ! grep -Fq 'void OmniboxResultView::UpdateMouseHoverFromEvent(' "$result"; then
  edit "$result" -e '/^void OmniboxResultView::UpdateHoverState() {/i\void OmniboxResultView::UpdateMouseHoverFromEvent(\n    const ui::MouseEvent\& event) {\n  tmb_mouse_hovered_ = event.type() == ui::EventType::kMouseEntered;\n  UpdateHoverState();\n}\n'
fi
if ! grep -Fq 'TMB clears pointer hover on explicit surface/row leave.' "$result"; then
  edit "$result" \
    -e '/^void OmniboxResultView::OnMouseEntered(const ui::MouseEvent\& event) {/a\  tmb_mouse_hovered_ = true;' \
    -e '/^void OmniboxResultView::OnMouseExited(const ui::MouseEvent\& event) {/a\  // TMB clears pointer hover on explicit surface/row leave.\n  tmb_mouse_hovered_ = false;' \
    -e '/^bool OmniboxResultView::OnMouseDragged(const ui::MouseEvent\& event) {/a\  tmb_mouse_hovered_ = HitTestPoint(event.location());' \
    -e '/^void OmniboxResultView::SetMatch(const AutocompleteMatch\& match) {/a\  tmb_mouse_hovered_ = false;  // Reused rows start without stale pointer hover.'
fi
printf 'TMB omnibox pointer hover follows enter/exit events, including child views.\n'
