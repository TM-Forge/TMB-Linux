#!/usr/bin/env bash
# Place Chromium tab-modal dialogs (including the multi-file upload
# confirmation) inside the page instead of at the bottom edge of the toolbar.
set -euo pipefail
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB TAB MODAL POSITION' "$0" "$@"
fi
src="${1:?usage: tab_modal_position_tmb.sh chromium-src}"
file="$src/chrome/browser/ui/views/frame/tab_modal_dialog_host.cc"
[[ -f "$file" ]] || { echo "TMB tab modal host not found: $file" >&2; exit 1; }

python3 - "$file" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
marker = '// TMB keeps tab-modal dialogs inside the page, below the toolbar.'
if marker not in text:
    start = text.index('int TabModalDialogHost::GetDialogYCoordinate(')
    end = text.index('\n}\n', start) + len('\n}\n')
    body = text[start:end]
    old = '  return GetToolbarOverlappingYCoordinate();\n'
    if old not in body:
        raise SystemExit('TMB tab modal Y-coordinate return not found')
    new = '''  // TMB keeps tab-modal dialogs inside the page, below the toolbar.
  gfx::Rect contents_area = contents_container_view_->ConvertRectToWidget(
      contents_container_view_->GetLocalBounds());
  const int page_margin = 24;
  const int page_top = contents_area.y() + page_margin;
  const int page_bottom = contents_area.bottom() - dialog_height - page_margin;
  const int centered =
      contents_area.y() + (contents_area.height() - dialog_height) / 2;
  return std::clamp(centered, page_top, std::max(page_top, page_bottom));
'''
    body = body.replace(old, new, 1)
    text = text[:start] + body + text[end:]
    if '#include <algorithm>' not in text:
        text = text.replace(
            '#include "chrome/browser/ui/views/frame/tab_modal_dialog_host.h"\n',
            '#include "chrome/browser/ui/views/frame/tab_modal_dialog_host.h"\n\n'
            '#include <algorithm>\n', 1)
    open(path, 'w').write(text)
PY
printf 'TMB tab-modal dialogs now open inside the page, vertically centred in the web contents.\n'
