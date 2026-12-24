#!/usr/bin/env bash
# Reproducible TMB frame, suggestion contrast, media and Downloads cleanup.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB FRAME DOWNLOADS' "$0" "$@"
fi
src="${1:?usage: frame_downloads_tmb.sh chromium-src}"
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
edit() {
  local file="$1"; shift
  sed "$@" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
include() {
  local file="$1" header="$2"
  if ! grep -Fq "#include \"$header\"" "$file"; then
    edit "$file" -e "0,/#include /s@#include @#include \"$header\"\n#include @"
  fi
}

# The shared Linux painter adds a contrasting one-pixel outline even when
# frame shadow and layout gutters are disabled. Paint only the frame surface.
frame="$src/chrome/browser/ui/views/frame/browser_frame_view_linux.cc"
include "$frame" 'ui/views/window/frame_background.h'
include "$frame" 'ui/base/hit_test.h'
edit "$frame" -e '/^void BrowserFrameViewLinux::PaintRestoredFrameBorder(/,/^}/c\void BrowserFrameViewLinux::PaintRestoredFrameBorder(\n    gfx::Canvas* canvas) const {\n  // TMB paints the title bar without the Linux contrasting outline.\n  frame_background()->PaintMaximized(\n      canvas, GetNativeTheme(), GetColorProvider(), 0, 0, width());\n}'
if ! grep -Fq 'TMB maximized windows do not expose resize edges.' "$frame"; then
  edit "$frame" -e '/^int BrowserFrameViewLinux::NonClientHitTest(const gfx::Point& point) {$/a\  if (browser_widget()->IsMaximized() || browser_widget()->IsFullscreen()) {\n    // A maximized frame must leave edge and corner input to the page.\n    const int component = OpaqueBrowserFrameView::NonClientHitTest(point);\n    if (ui::IsResizingComponent(component)) return HTNOWHERE;\n    return component;\n  }'
fi

# Orange selection changes the foreground. Reapply cached RenderText colors
# when selection/hover changes, including the transition back to a dark row.
result="$src/chrome/browser/ui/views/omnibox/omnibox_result_view.cc"
if ! grep -Fq 'TMB refreshes text colors on every suggestion state change.' "$result"; then
  edit "$result" -e '/^void OmniboxResultView::ApplyThemeAndRefreshIcons(bool force_reapply_styles) {$/a\  // TMB refreshes text colors on every suggestion state change.\n  force_reapply_styles = true;'
fi
colors="$src/chrome/browser/ui/color/chrome_color_mixers.cc"
if ! grep -Fq 'TMB explicit normal and highlighted suggestion palettes.' "$colors"; then
  awk '
    /^void AddChromeColorMixers\(/ {inside=1}
    inside && /^}/ {
      print "  // TMB explicit normal and highlighted suggestion palettes.";
      print "  tmb[kColorOmniboxText] = {SkColorSetRGB(0xEE, 0xEE, 0xF0)};";
      print "  tmb[kColorOmniboxResultsTextDimmed] = {SkColorSetRGB(0xC8, 0xC8, 0xCE)};";
      print "  tmb[kColorOmniboxResultsUrl] = {orange};";
      print "  for (auto id : {kColorOmniboxResultsTextSelected, kColorOmniboxResultsUrlSelected,";
      print "                  kColorOmniboxResultsTextDimmedSelected, kColorOmniboxResultsTextSecondarySelected,";
      print "                  kColorOmniboxResultsTextPositiveSelected, kColorOmniboxResultsTextNegativeSelected,";
      print "                  kColorOmniboxResultsIconSelected, kColorOmniboxResultsIconHovered}) {";
      print "    tmb[id] = {dark};";
      print "  }";
      inside=0;
    }
    {print}
  ' "$colors" > "$work/edit"
  copy_changed "$work/edit" "$colors"
fi

# This is Save Video Frame, not a normal download toolbar button. Hide it
# initially and on every supported-action update while retaining PiP.
media="$src/components/global_media_controls/public/views/media_item_ui_updated_view.cc"
if ! grep -Fq 'save_video_frame_button_->SetVisible(false);' "$media"; then
  edit "$media" -e '/      IDS_MEDIA_MESSAGE_CENTER_MEDIA_NOTIFICATION_ACTION_SAVE_VIDEO_FRAME);/a\  save_video_frame_button_->SetVisible(false);'
fi
if ! grep -Fq 'TMB removes Save Video Frame from global media controls.' "$media"; then
  edit "$media" -e '/    if (should_show != button->GetVisible()) {/i\    // TMB removes Save Video Frame from global media controls.\n    if (button == save_video_frame_button_) should_show = false;'
fi

prefs="$src/chrome/browser/prefs/chrome_command_line_pref_store.cc"
include "$prefs" 'base/files/file_util.h'
if grep -Fq 'TMB locks download location and disables both download toggles.' "$prefs"; then
  # Update Chromium trees that already have the previous automatic-download patch.
  edit "$prefs" \
    -e 's/TMB locks download location and disables both download toggles\./TMB requires confirmation before every download./' \
    -e 's/SetValue("download.prompt_for_download", base::Value(false)/SetValue("download.prompt_for_download", base::Value(true)/'
elif ! grep -Fq 'TMB requires confirmation before every download.' "$prefs"; then
  edit "$prefs" -e '/  ApplyExplicitlyAllowedPortSwitch();/a\  // TMB requires confirmation before every download.\n  SetValue("download.default_directory",\n           base::Value(base::GetHomeDir().AppendASCII("Downloads").value()),\n           WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);\n  SetValue("download.prompt_for_download", base::Value(true),\n           WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);\n  SetValue("download_bubble.partial_view_enabled", base::Value(false),\n           WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);'
fi
download="$src/chrome/browser/download/download_prefs.cc"
include "$download" 'base/files/file_util.h'
edit "$download" -e '/^base::FilePath DownloadPrefs::DownloadPath() const {$/,/^}/c\base::FilePath DownloadPrefs::DownloadPath() const {\n  return SanitizeDownloadTargetPath(base::GetHomeDir().AppendASCII("Downloads"));\n}' \
  -e '/^bool DownloadPrefs::PromptForDownload() const {$/,/^}/c\bool DownloadPrefs::PromptForDownload() const {\n  return true;  // TMB requires the user to confirm each download.\n}'
bubble="$src/chrome/browser/download/bubble/download_bubble_prefs.cc"
edit "$bubble" -e '/^bool IsDownloadBubblePartialViewEnabled(Profile\* profile) {$/,/^}/c\bool IsDownloadBubblePartialViewEnabled(Profile*) {\n  return false;  // TMB never opens the completed-download partial view.\n}'

# Keep the Downloads toolbar icon centered, remove its active underline, and
# disable Chrome's large fly-to-toolbar animation when a download starts.
download_ui="$src/chrome/browser/ui/views/download/bubble/download_toolbar_ui_controller.cc"
download_header="$src/chrome/browser/ui/views/download/bubble/download_toolbar_ui_controller.h"
if ! grep -Fq 'TMB keeps the Downloads icon centered without an active underline.' "$download_ui"; then
  grep -Fq 'action_item_->SetProperty(kActionItemUnderlineIndicatorKey, is_icon_active);' "$download_ui" || {
    printf 'TMB download patch: expected active underline assignment is missing.\n' >&2; exit 1;
  }
  edit "$download_ui" \
    -e 's@action_item_->SetProperty(kActionItemUnderlineIndicatorKey, is_icon_active);@// TMB keeps the Downloads icon centered without an active underline.\n  action_item_->SetProperty(kActionItemUnderlineIndicatorKey, false);@'
fi
if ! grep -Fq 'TMB disables the large fly-to-toolbar download animation.' "$download_header"; then
  grep -Fq 'bool show_download_started_animation_ = true;' "$download_header" || {
    printf 'TMB download patch: expected download animation setting is missing.\n' >&2; exit 1;
  }
  edit "$download_header" \
    -e 's@bool show_download_started_animation_ = true;@// TMB disables the large fly-to-toolbar download animation.\n  bool show_download_started_animation_ = false;@'
fi

# Keep the history footer flush with the bottom edge of the bubble. The
# standard DOWNLOAD_ROW border adds an unused lower strip beneath the button.
footer="$src/chrome/browser/ui/views/download/bubble/download_dialog_view.cc"
include "$footer" 'ui/gfx/geometry/insets.h'
if ! grep -Fq 'TMB removes unused space below the download-history button.' "$footer"; then
  edit "$footer" -e '/^void DownloadDialogView::AddFooter() {$/,/^}/c\void DownloadDialogView::AddFooter() {\n  // TMB removes unused space below the download-history button.\n  gfx::Insets insets = GetLayoutInsets(DOWNLOAD_ROW);\n  insets.set_bottom(0);\n  AddChildView(\n      std::make_unique<ShowAllDownloadsButton>(base::BindRepeating(\n          &DownloadDialogView::ShowAllDownloads, base::Unretained(this))))\n      ->SetBorder(views::CreateEmptyBorder(insets));\n}'
fi

# Remove both the actual settings template and navigation link; disabling
# page visibility also prevents registration of the /downloads settings route.
sed 's/for section in appearance onStartup languages system; do/for section in downloads; do/' \
  "$root/scripts/audit_settings_tmb.sh" > "$work/remove_downloads"
bash "$work/remove_downloads" "$src"
edit "$src/chrome/browser/resources/settings/page_visibility.ts" -e 's/downloads: true,/downloads: false,/g'

bash "$root/scripts/pip_context_tmb.sh" "$src"

printf 'TMB title outline, suggestion colors, media Save Frame, download confirmation, and quiet Downloads icon applied.\n'
