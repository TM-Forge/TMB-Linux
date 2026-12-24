'use strict';
const fs = require('node:fs');
const path = require('node:path');
const src = process.argv[2];
if (!src) throw new Error('Chromium source path is required');
function edit(file, transform) {
  const p = path.join(src, file);
  const before = fs.readFileSync(p, 'utf8');
  const after = transform(before);
  if (before !== after) fs.writeFileSync(p, after);
}
const dir = 'chrome/browser/ui/views/omnibox/';
edit(dir + 'omnibox_result_view.cc', text => {
  text = text.replace(/  if \(match.destination_url != match_\.destination_url \|\| match.type != match_\.type\)\n    tmb_mouse_hovered_ = false;[^\n]*/, '  tmb_mouse_hovered_ = false;  // Search updates invalidate pointer hover.');
  text = text.replace(/void OmniboxResultView::OnMouseEntered\(const ui::MouseEvent& event\) \{[\s\S]*?\n\}/, 'void OmniboxResultView::OnMouseEntered(const ui::MouseEvent&) {\n  // Layout-generated enter events must not select a suggestion while typing.\n}');
  const start = text.indexOf('void OmniboxResultView::UpdateMouseHoverFromEvent(');
  const end = text.indexOf('void OmniboxResultView::UpdateHoverState()', start);
  if (start < 0 || end < 0) throw new Error('Hover event implementation missing');
  const body = [
    'void OmniboxResultView::UpdateMouseHoverFromEvent(',
    '    const ui::MouseEvent& event) {',
    '  if (event.type() == ui::EventType::kMouseEntered) return;',
    '  gfx::Point point = event.location();',
    '  views::View::ConvertPointToTarget(',
    '      static_cast<views::View*>(event.target()), this, &point);',
    '  const bool inside = HitTestPoint(point);',
    '  if (event.type() == ui::EventType::kMouseExited) {',
    '    if (inside) return;  // Moving between children remains inside the row.',
    '    tmb_mouse_hovered_ = false;',
    '    UpdateHoverState();',
    '    return;',
    '  }',
    '  if (!inside) return;',
    '  // A real pointer move activates one row and clears every stale row.',
    '  for (size_t i = 0; auto* row = popup_view_->result_view_at(i); ++i) {',
    '    const bool hovered = row == this;',
    '    if (row->tmb_mouse_hovered_ != hovered) {',
    '      row->tmb_mouse_hovered_ = hovered;',
    '      row->UpdateHoverState();',
    '    }',
    '  }',
    '}',
    '',
    ''
  ].join('\n');
  return text.slice(0, start) + body + text.slice(end);
});
edit(dir + 'omnibox_mouse_enter_exit_handler.cc', text => {
  if (text.includes('event->type() == ui::EventType::kMouseMoved')) return text;
  return text.replace('event->type() == ui::EventType::kMouseExited) {', 'event->type() == ui::EventType::kMouseExited ||\n      event->type() == ui::EventType::kMouseMoved) {');
});
console.log('TMB suggestion hover resets on search updates and follows pointer movement.');

edit(dir + 'omnibox_suggestion_button_row_view.cc', text => {
  const marker = '  // TMB hides keyword-search provider buttons for every search engine.';
  if (text.includes(marker)) return text;
  const start = text.indexOf('void OmniboxSuggestionButtonRowView::UpdateFromModel() {');
  const end = text.indexOf('\nvoid OmniboxSuggestionButtonRowView::', start + 1);
  if (start < 0 || end < 0) throw new Error('Suggestion button visibility implementation missing');
  const body = text.slice(start, end);
  const pattern = /  if \(match\(\)\.HasInstantKeyword\([\s\S]*?\n  for \(const auto& action_button : action_buttons_\) \{/;
  if (!pattern.test(body)) throw new Error('Keyword search button visibility block missing');
  const replacement = [
    marker,
    '  // Keep the keyword match row and normal Enter-to-search behavior; remove',
    '  // only the inline "Search <provider>" pill from the suggestion list.',
    '  keyword_button_->SetVisible(false);',
    '',
    '  for (const auto& action_button : action_buttons_) {'
  ].join('\n');
  return text.slice(0, start) + body.replace(pattern, replacement) + text.slice(end);
});
console.log('TMB hides inline keyword-search buttons for all search providers.');

edit(dir + 'omnibox_popup_view_views.h', text => {
  if (text.includes('friend class OmniboxResultView;')) return text;
  return text.replace('\n private:\n', '\n private:\n  // Suggestion rows coordinate a single pointer hover across the popup.\n  friend class OmniboxResultView;\n');
});
