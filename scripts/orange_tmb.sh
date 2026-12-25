#!/usr/bin/env bash
# TMB dark/orange UI, full rectangular targets and local-only History.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB ORANGE' "$0" "$@"
fi
src="$1"
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
sed_changed() {
  local file="$1"; shift
  sed "$@" "$file" > "$work/edit"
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
before_end() {
  local file="$1" anchor="$2" marker="$3" body="$4"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v body="$body" '
    index($0,anchor) {inside=1}
    inside && $0=="}" {
      while((getline line<body)>0) print line;
      close(body); inside=0; done=1;
    }
    {print}
    END {if(!done) exit 3}
  ' "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
# Disable intro/welcome and ship no executable welcome content.
sed_changed "$src/chrome/browser/ui/webui/chrome_web_ui_configs.cc" '/map.AddWebUIConfig(std::make_unique<IntroUIConfig>());/c\  // TMB removes the intro and welcome WebUI registration.'
copy_changed "$root/assets/tmb/blank_new_tab.html" "$src/chrome/browser/resources/intro/welcome/welcome.html"
cat > "$work/welcome" <<'TS'
// TMB has no welcome content, scripts, media or recommendations.
import {html} from '//resources/lit/v3_0/lit.rollup.js';

export function getHtml() {
  return html``;
}
TS
copy_changed "$work/welcome" "$src/chrome/browser/resources/intro/welcome/app.html.ts"
cat > "$work/welcome_app" <<'TS'
// Copyright 2026 The Chromium Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

// TMB has no welcome controller, buttons or media.
import {CrLitElement} from 'tmb://resources/lit/v3_0/lit.rollup.js';

import {getHtml} from './app.html.js';

export class WelcomeAppElement extends CrLitElement {
  static get is(): string {
    return 'welcome-app';
  }

  override render() {
    return getHtml();
  }
}

declare global {
  interface HTMLElementTagNameMap {
    'welcome-app': WelcomeAppElement;
  }
}

customElements.define(WelcomeAppElement.is, WelcomeAppElement);
TS
copy_changed "$work/welcome_app" "$src/chrome/browser/resources/intro/welcome/app.ts"

# Delete synced-tabs UI from the existing History frontend.
sed_changed "$src/chrome/browser/resources/history/side_bar.html.ts" '/  <a id="syncedTabs"/,/  <\/a>/d'
sed_changed "$src/chrome/browser/resources/history/side_bar.ts" '/^    syncedTabs: HTMLElement,$/d'
history_html="$src/chrome/browser/resources/history/app.html.ts"
if grep -Fq 'this.syncedTabsSelected_() ? html' "$history_html"; then
  awk '
    index($0,"this.syncedTabsSelected_() ? html") {
      print "    <!-- TMB history has no synced-device view. -->"; skip=1; next;
    }
    skip && index($0,sprintf("%c : \047\047}",96)) {skip=0; done=1; next}
    skip {next}
    {print}
    END {if(!done || skip) exit 3}
  ' "$history_html" > "$work/edit"
  copy_changed "$work/edit" "$history_html"
fi
router="$src/chrome/browser/resources/history/router.ts"
if ! grep -Fq 'TMB redirects the removed synced-tabs route to local history.' "$router"; then
  sed_changed "$router" '/  private onPathChanged_(newPath: string) {/a\    // TMB redirects the removed synced-tabs route to local history.\n    if (newPath === \x27/syncedTabs\x27 || newPath.startsWith(\x27/syncedTabs/\x27)) {\n      history.replaceState(null, \x27\x27, \x27/\x27);\n      newPath = \x27/\x27;\n      this.lastSelectedTab = 0;\n    }'
fi
history_app="$src/chrome/browser/resources/history/app.ts"
if ! grep -Fq 'TMB local history never queries foreign sessions.' "$history_app"; then
  sed_changed "$history_app" '/    foreignSessionBrowserProxyFactory.getInstance()$/,/        .then(({sessions}) => this.setForeignSessions_(sessions));$/c\    // TMB local history never queries foreign sessions.'
fi
css="$src/chrome/browser/resources/history/app.css"
if ! grep -Fq 'TMB local history has no account or AI promotions.' "$css"; then
  cat >> "$css" <<'CSS'

/* TMB local history has no account or AI promotions. */
history-sync-promo,
history-cross-device-signin-promo,
history-embeddings-promo,
#historyEmbeddingsDisclaimer {
  display: none !important;
}
CSS
fi
item_css="$src/chrome/browser/resources/history/history_item.css"
if grep -Fq 'TMB keeps each History row action menu visible.' "$item_css"; then
  awk '/^\/\* TMB keeps each History row action menu visible\. \*\/$/ {exit} {print}' \
    "$item_css" > "$work/edit"
  copy_changed "$work/edit" "$item_css"
fi
cat > "$work/item_options" <<'CSS'
#options {
  align-items: center;
  display: flex;
  flex: 0 0 44px;
  height: var(--item-height);
  justify-content: flex-end;
  width: 44px;
}
CSS
rewrite "$item_css" '#options {' 'TMB history row actions have one fixed menu slot.' "$work/item_options"
cat > "$work/item_menu" <<'CSS'
#menuButton {
  --cr-icon-button-margin-end: 20px;
  --cr-icon-button-margin-start: 0;
  --cr-icon-button-icon-size: 16px;
  --cr-icon-button-size: 24px;
  display: block !important;
  opacity: 1 !important;
  visibility: visible !important;
}
CSS
rewrite "$item_css" '#menuButton {' 'TMB history row menu remains visible.' "$work/item_menu"
# Keep the search icon visible while the user is editing the omnibox.
location="$src/chrome/browser/ui/views/location_bar/location_bar_view.cc"
if ! grep -Fq 'TMB keeps the search icon visible while editing.' "$location"; then
  sed_changed "$location" '/^  if (ShouldShowKeywordBubble()) {$/c\  // TMB keeps the search icon visible while editing.\n  if (ShouldShowKeywordBubble()) {'
fi
cat > "$work/location_width" <<'CPP'
int LocationBarView::GetMinimumLeadingWidth() const {
  // TMB reserves search-icon width while the omnibox is edited.
  if (ShouldShowKeywordBubble()) {
    return 0;
  }
  if (location_icon_view_->GetShowText()) {
    return location_icon_view_->GetMinimumLabelTextWidth();
  }
  return GetLayoutConstant(LayoutConstant::kLocationBarElementPadding) +
         location_icon_view_->GetMinimumSize().width();
}
CPP
rewrite "$location" 'int LocationBarView::GetMinimumLeadingWidth() const {' 'TMB reserves search-icon width while editing' "$work/location_width"
sed_changed "$location" 's/omnibox_view_->model()/omnibox_controller_->edit_model()/g'
# Use full local bounds, without stroke or scale-dependent inset.
tabs="$src/chrome/browser/ui/views/tabs/common/horizontal_tab_style_views.cc"
cat > "$work/tab_path" <<'CPP'
SkPath HorizontalTabStyleViews::GetPath(TabStyle::PathType,
                                        float scale,
                                        const TabPathFlags& flags) const {
  // TMB tab paths cover every pixel of the rectangular local bounds.
  const gfx::Rect bounds =
      flags.render_units == TabStyle::RenderUnits::kDips
          ? delegate_->GetView()->GetLocalBounds()
          : gfx::ScaleToEnclosingRect(delegate_->GetView()->GetLocalBounds(),
                                      scale);
  return SkPath::Rect(gfx::RectToSkRect(bounds));
}
CPP
rewrite "$tabs" 'SkPath HorizontalTabStyleViews::GetPath(' 'TMB tab paths cover every pixel' "$work/tab_path"
cat > "$work/stroke" <<'CPP'
int HorizontalTabStyleViews::GetStrokeThickness() const {
  // TMB tabs have no dark outline or reserved stroke pixels.
  return 0;
}
CPP
rewrite "$tabs" 'int HorizontalTabStyleViews::GetStrokeThickness() const {' 'TMB tabs have no dark outline' "$work/stroke"
cat > "$work/separators" <<'CPP'
void HorizontalTabStyleViews::PaintSeparators(gfx::Canvas*) const {
  // TMB hover backgrounds meet neighboring tabs without a separator gutter.
}
CPP
rewrite "$tabs" 'void HorizontalTabStyleViews::PaintSeparators(gfx::Canvas* canvas) const {' 'TMB hover backgrounds meet neighboring tabs' "$work/separators"
cat > "$work/tab_colors" <<'CPP'
TabStyle::TabColors TabStyle::CalculateTargetColors(
    const TabSelectionState state,
    const bool apparently_active,
    const bool hovered,
    const bool frame_active,
    const ui::ColorProvider* color_provider) const {
  // TMB uses dark text and icons on orange tab hover backgrounds.
  const SkColor foreground_color =
      hovered ? color_provider->GetColor(kColorToolbarButtonIconHovered)
              : GetTabForegroundColor(apparently_active, hovered, frame_active,
                                      color_provider);
  const SkColor background_color =
      GetTabBackgroundColor(state, hovered, frame_active, color_provider);
  const ui::ColorId focus_ring_color =
      apparently_active ? kColorTabFocusRingActive : kColorTabFocusRingInactive;
  const ui::ColorId close_button_focus_ring_color =
      apparently_active ? kColorTabCloseButtonFocusRingActive
                        : kColorTabCloseButtonFocusRingInactive;
  return {foreground_color, background_color, focus_ring_color,
          close_button_focus_ring_color};
}
CPP
rewrite "$src/chrome/browser/ui/tabs/tab_style.cc" 'TabStyle::TabColors TabStyle::CalculateTargetColors(' 'TMB uses dark text and icons on orange tab hover backgrounds.' "$work/tab_colors"
cat > "$work/frame" <<'CPP'
gfx::Insets BrowserFrameViewLayoutLinux::RestoredFrameBorderInsets() const {
  // TMB has no visible top, side or bottom frame gutter.
  return gfx::Insets();
}
CPP
rewrite "$src/chrome/browser/ui/views/frame/browser_frame_view_layout_linux.cc" 'gfx::Insets BrowserFrameViewLayoutLinux::RestoredFrameBorderInsets() const {' 'TMB has no visible top, side or bottom frame gutter.' "$work/frame"
cat > "$work/frame_shadow" <<'CPP'
bool BrowserFrameViewLinux::ShouldDrawRestoredFrameShadow() const {
  // TMB has no client-drawn shadow gutter or excluded input margin.
  return false;
}
CPP
rewrite "$src/chrome/browser/ui/views/frame/browser_frame_view_linux.cc" 'bool BrowserFrameViewLinux::ShouldDrawRestoredFrameShadow() const {' 'TMB has no client-drawn shadow gutter or excluded input margin.' "$work/frame_shadow"

# Both old and new + buttons have their own corner/paint implementations.
button="$src/chrome/browser/ui/views/tabs/tab_strip_control_button.cc"
sed_changed "$button" 's/gfx::Rect rect(view->GetContentsBounds());/gfx::Rect rect(view->GetLocalBounds());/'
cat > "$work/button_radius" <<'CPP'
int TabStripControlButton::GetCornerRadius() const {
  // TMB tab-strip controls are rectangular.
  return 0;
}
CPP
rewrite "$button" 'int TabStripControlButton::GetCornerRadius() const {' 'TMB tab-strip controls are rectangular.' "$work/button_radius"
cat > "$work/scaled_radius" <<'CPP'
float TabStripControlButton::GetScaledCornerRadius(float, Edge) const {
  // TMB explicit and animated control radii stay at zero.
  return 0;
}
CPP
rewrite "$button" 'float TabStripControlButton::GetScaledCornerRadius(' 'TMB explicit and animated control radii stay at zero.' "$work/scaled_radius"
sed_changed "$src/chrome/browser/ui/views/tabs/tab_strip_control_button.h" 's/^  Edge fixed_flat_edge_;/  [[maybe_unused]] Edge fixed_flat_edge_;/'
cat > "$work/button_background" <<'CPP'
void TabStripControlButton::UpdateBackground() {
  // TMB tab-strip control backgrounds fill the entire target, including insets.
  if (const auto* provider = GetColorProvider()) {
    SetBackground(views::CreateSolidBackground(
        provider->GetColor(GetBackgroundColor())));
  }
}
CPP
rewrite "$button" 'void TabStripControlButton::UpdateBackground() {' 'TMB tab-strip control backgrounds fill the entire target' "$work/button_background"
sed_changed "$button" 's/SetImageModel(views::Button::STATE_HOVERED, icon_image_model);/SetImageModel(views::Button::STATE_HOVERED, ui::ImageModel::FromVectorIcon(\n      icon_.get(), kColorToolbarButtonIconHovered, kIconSize));/'
cat > "$work/flat_radius" <<'CPP'
gfx::RoundedCornersF TabStripFlatEdgeButton::GetButtonCornerRadii() const {
  // TMB new tab-strip controls have four square corners.
  return gfx::RoundedCornersF();
}
CPP
rewrite "$src/chrome/browser/ui/views/tabs/shared/tab_strip_flat_edge_button.cc" 'gfx::RoundedCornersF TabStripFlatEdgeButton::GetButtonCornerRadii() const {' 'TMB new tab-strip controls have four square corners.' "$work/flat_radius"
sed_changed "$src/chrome/browser/ui/views/frame/horizontal_tab_strip_region_view.cc" '/new_tab_button_->SetProperty(views::kCrossAxisAlignmentKey,/,+1s/views::LayoutAlignment::kCenter/views::LayoutAlignment::kStretch/'

# Lock the color-provider key even for existing themes or incognito windows.
cat > "$work/theme_key" <<'CPP'
  // TMB locks every browser window to the dark orange palette.
  key.color_mode = ui::ColorProviderKey::ColorMode::kDark;
  key.user_color = SkColorSetRGB(0xFF, 0x78, 0x18);
  key.user_color_source = ui::ColorProviderKey::UserColorSource::kAccent;
  key.scheme_variant = ui::ColorProviderKey::SchemeVariant::kTonalSpot;
  key.custom_theme = nullptr;
CPP
theme="$src/chrome/browser/themes/theme_service.cc"
cat > "$work/no_theme_images" <<'CPP'
bool ThemeService::BrowserThemeProvider::HasCustomImage(int) const {
  // TMB locked colors cannot be covered by images from a stored theme.
  return false;
}
CPP
rewrite "$theme" 'bool ThemeService::BrowserThemeProvider::HasCustomImage(int id) const {' 'TMB locked colors cannot be covered by images from a stored theme.' "$work/no_theme_images"
if ! grep -Fq 'TMB locks every browser window to the dark orange palette.' "$theme"; then
  awk -v body="$work/theme_key" '
    /ui::ColorProviderKey ThemeService::GetColorProviderKey\(/ {inside=1}
    inside && /^  return key;/ {
      while((getline line<body)>0) print line; close(body); done=1; inside=0;
    }
    {print}
    END {if(!done) exit 3}
  ' "$theme" > "$work/edit"
  copy_changed "$work/edit" "$theme"
fi
# Override final colors after native, custom-theme and app mixers.
mixers="$src/chrome/browser/ui/color/chrome_color_mixers.cc"
if ! grep -Fq '#include "ui/color/color_mixer.h"' "$mixers"; then
  sed_changed "$mixers" '/#include "ui\/color\/color_provider_utils.h"/a\#include "ui/color/color_id.h"\n#include "ui/color/color_mixer.h"\n#include "ui/color/color_provider.h"\n#include "third_party/skia/include/core/SkColor.h"'
fi
if ! grep -Fq '#include "ui/color/color_recipe.h"' "$mixers"; then
  sed_changed "$mixers" '/#include "ui\/color\/color_mixer.h"/a\#include "ui/color/color_recipe.h"'
fi
if ! grep -Fq '#include "chrome/browser/ui/color/chrome_color_id.h"' "$mixers"; then
  sed_changed "$mixers" '/#include "chrome\/browser\/ui\/color\/chrome_color_mixers.h"/a\#include "chrome/browser/ui/color/chrome_color_id.h"'
fi
cat > "$work/palette" <<'CPP'
  // TMB final dark/orange colors override OS and stored theme colors.
  ui::ColorMixer& tmb = provider->AddMixer();
  constexpr SkColor orange = SkColorSetRGB(0xFF, 0x78, 0x18);
  // Selected and hovered tabs use the same bright orange.
  constexpr SkColor selected = SkColorSetRGB(0xFF, 0x78, 0x18);
  constexpr SkColor dark = SkColorSetRGB(0x18, 0x19, 0x1C);
  constexpr SkColor surface = SkColorSetRGB(0x24, 0x25, 0x29);
  constexpr SkColor text = SkColorSetRGB(0xE9, 0xE9, 0xEE);
  // TMB removes the orange hairline between the toolbar and page.
  tmb[kColorToolbarContentAreaSeparator] = {SK_ColorTRANSPARENT};
CPP
while read -r value ids; do
  for id in $ids; do printf '  tmb[%s] = {%s};\n' "$id" "$value" >> "$work/palette"; done
done <<'COLORS'
orange ui::kColorAccent ui::kColorSysPrimary ui::kColorSysStateHover ui::kColorSysStateHoverOnProminent ui::kColorSysStateHoverOnSubtle ui::kColorSysStateFocusRing ui::kColorFocusableBorderFocused ui::kColorLinkForeground ui::kColorLinkForegroundDefault ui::kColorButtonBackgroundProminent ui::kColorButtonBackgroundProminentFocused ui::kColorTextSelectionBackground ui::kColorMenuItemBackgroundSelected ui::kColorAppMenuRowBackgroundHovered kColorToolbarInkDropHover kColorTabStripControlButtonInkDrop kColorNewTabButtonFocusRing kColorTabBackgroundInactiveHoverFrameActive kColorTabBackgroundInactiveHoverFrameInactive kColorTabBackgroundSelectedHoverFrameActive kColorTabBackgroundSelectedHoverFrameInactive kColorOmniboxSelectionBackground kColorOmniboxResultsBackgroundHovered kColorNavMenuItemBackgroundHover
selected ui::kColorSysPrimaryContainer ui::kColorSysStatePressed kColorToolbarInkDropRipple kColorTabStripControlButtonInkDropRipple kColorTabBackgroundActiveFrameActive kColorTabBackgroundActiveFrameInactive kColorTabBackgroundSelectedFrameActive kColorTabBackgroundSelectedFrameInactive kColorOmniboxResultsBackgroundSelected kColorNavMenuItemBackgroundSelected
dark ui::kColorSysOnPrimary ui::kColorButtonForegroundProminent ui::kColorTextSelectionForeground ui::kColorMenuItemForegroundSelected kColorToolbarButtonIconHovered kColorTabForegroundActiveFrameActive kColorTabForegroundActiveFrameInactive kColorOmniboxResultsIconHovered kColorOmniboxResultsIconSelected kColorOmniboxResultsTextSelected kColorOmniboxResultsUrlSelected kColorNavMenuItemSelected
surface ui::kColorFrameActive ui::kColorFrameInactive kColorToolbar kColorLocationBarBackground kColorLocationBarBackgroundHovered kColorLocationBarBorderOpaque kColorNewTabButtonBackgroundFrameActive kColorNewTabButtonBackgroundFrameInactive kColorNewTabButtonCRBackgroundFrameActive kColorNewTabButtonCRBackgroundFrameInactive kColorTabBackgroundInactiveFrameActive kColorTabBackgroundInactiveFrameInactive
text ui::kColorSysOnPrimaryContainer kColorTabForegroundInactiveFrameActive kColorTabForegroundInactiveFrameInactive
SK_ColorTRANSPARENT kColorLocationBarBorder kColorTabStrokeFrameActive kColorTabStrokeFrameInactive kColorTabDividerFrameActive kColorTabDividerFrameInactive kColorToolbarTopSeparatorFrameActive kColorToolbarTopSeparatorFrameInactive
COLORS
before_end "$mixers" 'void AddChromeColorMixers(' 'TMB final dark/orange colors override OS and stored theme colors.' "$work/palette"
# Keep this patch updateable when the final palette marker already exists.
sed_changed "$mixers" 's/constexpr SkColor selected = SkColorSetRGB([^)]*);/constexpr SkColor selected = SkColorSetRGB(0xFF, 0x78, 0x18);/'
if ! grep -Fq 'TMB removes the orange hairline between the toolbar and page.' "$mixers"; then
  sed_changed "$mixers" '/^  constexpr SkColor surface =/a\  // TMB removes the orange hairline between the toolbar and page.\n  tmb[kColorToolbarContentAreaSeparator] = {kColorToolbar};'
fi
sed_changed "$mixers" 's/tmb\[kColorToolbarContentAreaSeparator\] = {surface};/tmb[kColorToolbarContentAreaSeparator] = {SK_ColorTRANSPARENT};/'
sed_changed "$mixers" 's/tmb\[kColorToolbarContentAreaSeparator\] = {kColorToolbar};/tmb[kColorToolbarContentAreaSeparator] = {SK_ColorTRANSPARENT};/'

# Legacy WebUI palette fallbacks use orange while retaining their API names.
css="$src/ui/webui/resources/cr_elements/cr_shared_vars.css"
for spec in '50:255, 243, 232' '100:255, 225, 201' '200:255, 193, 140' '300:255, 167, 94' '400:255, 144, 64' '500:255, 120, 24' '600:232, 103, 18' '700:201, 84, 12' '800:159, 66, 9' '900:107, 45, 6'; do
  IFS=: read -r level rgb <<< "$spec"
  sed_changed "$css" "s/--google-blue-$level-rgb:.*/--google-blue-$level-rgb: $rgb; \\/\\* TMB orange palette. \\*\\//"
done
printf 'TMB dark/orange theme and full rectangular UI applied; no intro/welcome or synced-tabs UI.\n'
