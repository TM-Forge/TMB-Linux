#!/usr/bin/env bash
# Apply the final TMB UI exclusions with distro shell utilities.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB FINALIZE MINIMAL' "$0" "$@"
fi
src="${1:?usage: finalize_minimal_tmb.sh chromium-src}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
sed_changed() {
  local file="$1"
  shift
  sed "$@" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
rewrite() {
  local file="$1" anchor="$2" marker="$3" snippet="$4"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v body="$snippet" '
    !done && !skip && index($0, anchor) {
      while ((getline line < body) > 0) print line;
      close(body); skip = 1; next;
    }
    skip { if ($0 == "}") { skip = 0; done = 1 } next }
    { print }
    END { if (!done || skip) exit 3 }
  ' "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
insert() {
  local file="$1" anchor="$2" marker="$3" snippet="$4"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v body="$snippet" '
    { print }
    !done && index($0, anchor) {
      while ((getline line < body) > 0) print line;
      close(body); done = 1;
    }
    END { if (!done) exit 3 }
  ' "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}

# More tools has no UI entry. Developer tools remains a keyboard command.
menu="$src/chrome/browser/ui/toolbar/app_menu_model.cc"
cat > "$work/tools" <<'CPP'
void ToolsMenuModel::Build(BrowserWindowInterface*) {
  // TMB has no More tools buttons; DevTools remains available by shortcut.
}
CPP
rewrite "$menu" 'void ToolsMenuModel::Build(' 'TMB has no More tools buttons' "$work/tools"
if ! grep -Fq 'TMB removes the More tools menu entry.' "$menu"; then
  awk '
    index($0, "sub_menus_.push_back(std::make_unique<ToolsMenuModel>") {
      print "  // TMB removes the More tools menu entry.";
      skip = 1; next;
    }
    skip && /kMoreToolsMenuItem\);/ { skip = 0; done = 1; next }
    skip { next }
    { print }
    END { if (!done || skip) exit 3 }
  ' "$menu" > "$work/edit"
  copy_changed "$work/edit" "$menu"
fi
if ! grep -Fq 'TMB removes the Cast, Save and Share menu entry.' "$menu"; then
  awk '
    pending {
      if (index($0, "std::make_unique<SaveAndShareSubMenuModel>")) {
        print "  // TMB removes the Cast, Save and Share menu entry.";
        pending=0; skip=1; next;
      }
      print previous; pending=0;
    }
    skip && /kSaveAndShareMenuItem\);/ { skip=0; done=1; next }
    skip { next }
    /^  sub_menus_\.push_back\($/ { previous=$0; pending=1; next }
    { print }
    END { if(pending) print previous; if(!done || skip) exit 3 }
  ' "$menu" > "$work/edit"
  copy_changed "$work/edit" "$menu"
fi
manager="$src/chrome/browser/ui/views/app_menu/action_app_menu_manager.cc"
if ! grep -Fq 'TMB removes the More tools action-menu entry.' "$manager"; then
  python3 - "$manager" <<'PY'
import sys
from pathlib import Path
path = Path(sys.argv[1])
text = path.read_text()
start_marker = '        section.AddSubmenu(\n            kActionDeveloperSubmenu,'
end_marker = '            {.element_id = AppMenuModel::kMoreToolsMenuItem});\n'
start = text.find(start_marker)
end = text.find(end_marker, start)
if start < 0 or end < 0:
    raise SystemExit('error: More tools action-menu range not found')
text = text[:start] + '        // TMB removes the More tools action-menu entry.\n' + text[end + len(end_marker):]
path.write_text(text)
PY
fi
cat > "$work/no_default_menu" <<'CPP'
bool AppMenuModel::AddDefaultBrowserMenuItems() {
  // TMB has no default-browser recommendation in its menu.
  return false;
}
CPP
rewrite "$menu" 'bool AppMenuModel::AddDefaultBrowserMenuItems() {' 'TMB has no default-browser recommendation' "$work/no_default_menu"
cat > "$work/no_safety_menu" <<'CPP'
bool AppMenuModel::AddSafetyHubMenuItem() {
  // TMB has no Safety Hub recommendations in its menu.
  return false;
}
CPP
rewrite "$menu" 'bool AppMenuModel::AddSafetyHubMenuItem() {' 'TMB has no Safety Hub recommendations' "$work/no_safety_menu"
cat > "$work/no_default_prompt" <<'CPP'
bool ShouldShowPrompts() {
  // TMB never shows unsolicited default-browser prompts.
  return false;
}
CPP
rewrite "$src/chrome/browser/ui/startup/default_browser_prompt/default_browser_prompt_manager.cc" 'bool ShouldShowPrompts() {' 'TMB never shows unsolicited default-browser prompts' "$work/no_default_prompt"

# First-run onboarding used a removed profile-picker WebUI and could leave a
# new installation stuck on an empty window. Launch the browser directly.
cat > "$work/no_first_run" <<'CPP'
bool ShouldOpenFirstRun(Profile*) {
  // TMB starts directly without account onboarding or welcome recommendations.
  return false;
}
CPP
first_run="$src/chrome/browser/ui/startup/first_run_service.cc"
rewrite "$first_run" 'bool ShouldOpenFirstRun(Profile* profile) {' 'TMB starts directly without account onboarding' "$work/no_first_run"
sed_changed "$first_run" 's/^bool IsFirstRunEligibleProfile(/[[maybe_unused]] bool IsFirstRunEligibleProfile(/; s/^bool IsFirstRunEligibleProcess(/[[maybe_unused]] bool IsFirstRunEligibleProcess(/; s/RegisterBooleanPref(prefs::kFirstRunFinished, false);/RegisterBooleanPref(prefs::kFirstRunFinished, true);/'
cat > "$work/no_picker" <<'CPP'
ProfilePicker::AvailabilityOnStartup GetAvailabilityOnStartup() {
  // TMB never opens a profile picker at startup, including older profiles.
  return ProfilePicker::AvailabilityOnStartup::kDisabled;
}
CPP
rewrite "$src/chrome/browser/ui/profiles/profile_picker.cc" 'ProfilePicker::AvailabilityOnStartup GetAvailabilityOnStartup() {' 'TMB never opens a profile picker at startup' "$work/no_picker"

# Block every IPH/promo at the controller that all browser features share.
promo="$src/components/user_education/common/feature_promo/impl/feature_promo_controller_impl.cc"
cat > "$work/can_promo" <<'CPP'
FeaturePromoResult FeaturePromoControllerImpl::CanShowPromo(
    const FeaturePromoParams&, const UserEducationContextPtr&) const {
  // TMB has no feature recommendations or help promotions.
  return FeaturePromoResult::kBlockedByConfig;
}
CPP
rewrite "$promo" 'FeaturePromoResult FeaturePromoControllerImpl::CanShowPromo(' 'TMB has no feature recommendations' "$work/can_promo"
for method in MaybeShowPromo MaybeShowPromoForDemoPage; do
  cat > "$work/promo" <<CPP
void FeaturePromoControllerImpl::$method(
    FeaturePromoParams params, UserEducationContextPtr) {
  // TMB suppresses $method and completes the result callback.
  PostShowPromoResult(*params.feature,
                      std::move(params.show_promo_result_callback),
                      FeaturePromoResult::kBlockedByConfig);
}
CPP
  rewrite "$promo" "void FeaturePromoControllerImpl::$method(" "TMB suppresses $method and" "$work/promo"
done
cat > "$work/badge" <<'CPP'
user_education::DisplayNewBadge UserEducationService::MaybeShowNewBadge(
    content::BrowserContext*, const base::Feature&) {
  // TMB does not advertise features with New badges.
  return user_education::DisplayNewBadge();
}
CPP
rewrite "$src/chrome/browser/user_education/user_education_service.cc" 'user_education::DisplayNewBadge UserEducationService::MaybeShowNewBadge(' 'TMB does not advertise features with New badges' "$work/badge"

# Suppress native tooltips and tab hover-card tips as requested.
sed_changed "$src/ui/views/corewm/tooltip_controller.h" 's/bool tooltips_enabled_ = true;/bool tooltips_enabled_ = false;/'
cat > "$work/tooltip" <<'CPP'
void TooltipController::SetTooltipsEnabled(bool) {
  // TMB never enables hover or keyboard tooltip bubbles.
  tooltips_enabled_ = false;
  HideAndReset();
}
CPP
rewrite "$src/ui/views/corewm/tooltip_controller.cc" 'void TooltipController::SetTooltipsEnabled(bool enable) {' 'TMB never enables hover or keyboard tooltip bubbles' "$work/tooltip"
cat > "$work/hover_card" <<'CPP'
bool Tab::IsValidHoverCardTarget() const {
  // TMB tabs never display hover-card tips.
  return false;
}
CPP
rewrite "$src/chrome/browser/ui/views/tabs/tab.cc" 'bool Tab::IsValidHoverCardTarget() const {' 'TMB tabs never display hover-card tips' "$work/hover_card"

# Empty-input popups, promoted keywords, bookmarks, AI, and extension providers
# do not run. Typed address/search results retain their normal behavior.
cat > "$work/providers" <<'CPP'
  // TMB has no unsolicited omnibox suggestions or removed-feature providers.
  if (!provider || input_.IsZeroSuggest()) return false;
  switch (provider->type()) {
    case AutocompleteProvider::Type::kBookmark:
    case AutocompleteProvider::Type::kZeroSuggest:
    case AutocompleteProvider::Type::kZeroSuggestLocalHistory:
    case AutocompleteProvider::Type::kQueryTile:
    case AutocompleteProvider::Type::kMostVisitedSites:
    case AutocompleteProvider::Type::kDocument:
    case AutocompleteProvider::Type::kOnDeviceHead:
    case AutocompleteProvider::Type::kHistoryClusterProvider:
    case AutocompleteProvider::Type::kFeaturedSearch:
    case AutocompleteProvider::Type::kHistoryEmbeddings:
    case AutocompleteProvider::Type::kEnterpriseSearchAggregator:
    case AutocompleteProvider::Type::kUnscopedExtension:
    case AutocompleteProvider::Type::kContextualSearch:
    case AutocompleteProvider::Type::kTabGroup:
    case AutocompleteProvider::Type::kCrossDeviceTab:
      return false;
    default: break;
  }
CPP
insert "$src/components/omnibox/browser/autocomplete_controller.cc" '    const AutocompleteProvider* provider) const {' 'TMB has no unsolicited omnibox suggestions' "$work/providers"
cat > "$work/actions" <<'CPP'
void AutocompleteController::AttachActions() {
  // TMB has no recommended-action, AI, or search-pedal chips.
}
CPP
rewrite "$src/components/omnibox/browser/autocomplete_controller.cc" 'void AutocompleteController::AttachActions() {' 'TMB has no recommended-action' "$work/actions"
sed_changed "$src/components/omnibox/browser/autocomplete_controller.cc" 's/^constexpr bool is_android =/[[maybe_unused]] constexpr bool is_android =/'

# Both command paths reject the removed tools, while keeping DevTools shortcuts.
command_pattern='BOOKMARK|TRANSLATE|PRINT|READING|READ_MODE|PASSWORD|AUTOFILL|TAB_GROUP|TAB_SEARCH|GROUP_TARGET_TAB|GROUP_UNGROUPED|PROFILE|GLIC|GEMINI|CONTEXTUAL_TASK|ROUTE_MEDIA|SAVE_PAGE|SAVE_AND_SHARE|CREATE_SHORTCUT|COPY_URL|SEND_TAB_TO_SELF|QRCODE|SCREENSHOT|NAME_WINDOW|TOGGLE_VERTICAL_TABS|CUSTOMIZE_CHROME|TASK_MANAGER|PERFORMANCE|PROFILING_ENABLED|SHOW_CHROME_LABS|SET_BROWSER_AS_DEFAULT|UPGRADE_DIALOG|HELP_PAGE|CHROME_TIPS|CHROME_WHATS_NEW'
cat > "$work/commands" <<'CPP'
#ifndef UI_MENUS_TMB_COMMANDS_H_
#define UI_MENUS_TMB_COMMANDS_H_
namespace ui {
inline bool TmbRemovedCommand(int id) {
  switch (id) {
CPP
awk -v pattern="$command_pattern" '$1=="#define" && $2 ~ /^IDC_/ && $3 ~ /^[0-9]+$/ && $2 ~ pattern && $2 !~ /^IDC_DEBUG_PRINT/ && !seen[$3]++ {print "    case " $3 ":  // " $2}' "$src/chrome/app/chrome_command_ids.h" >> "$work/commands"
cat >> "$work/commands" <<'CPP'
      return true;
    default: return false;
  }
}
}  // namespace ui
#endif
CPP
copy_changed "$work/commands" "$src/ui/menus/tmb_commands.h"
extra_actions='NameWindow|ToggleVerticalTabs|CustomizeChrome|TaskManager|Performance|ProfilingEnabled|ShowChromeLabs|SetBrowserAsDefault|UpgradeDialog|HelpPage|ChromeTips|ChromeWhatsNew'
awk -v pattern="$extra_actions" '/^[[:space:]]*E\(kAction/ {n=$0; sub(/^[[:space:]]*E\(/,"",n); sub(/[^A-Za-z0-9_].*/,"",n); if(n ~ pattern) print "    case " n ":"}' "$src/chrome/browser/ui/actions/chrome_action_id.h" > "$work/extra_actions"
printf '    case kActionDeveloperSubmenu:\n' >> "$work/extra_actions"
actions_header="$src/chrome/browser/ui/tmb_removed_actions.h"
awk -v body="$work/extra_actions" '
  /^    case / { seen[$0]=1 }
  /^      return true;/ { while((getline line<body)>0) if(!seen[line]++) print line; close(body) }
  { print }
' "$actions_header" > "$work/edit"
copy_changed "$work/edit" "$actions_header"

# Menu selection fills the whole row, including the edges at separators.
cat > "$work/menu_width" <<'CPP'
  // TMB app-menu selection fills every row to its outer edges.
  parent->set_children_use_full_width(true);
CPP
insert "$src/chrome/browser/ui/views/toolbar/app_menu.cc" 'void AppMenu::PopulateMenu(MenuItemView* parent, MenuModel* model) {' 'TMB app-menu selection fills every row' "$work/menu_width"
cat > "$work/menu_background" <<'CPP'
void MenuItemView::PaintBackground(gfx::Canvas* canvas,
                                   PaintMode,
                                   bool paint_as_selected) {
  // TMB paints square menu backgrounds over the full row bounds.
  if (menu_item_background_.has_value()) {
    canvas->FillRect(GetLocalBounds(), GetColorProvider()->GetColor(
        menu_item_background_->background_color_id));
  }
  const auto& config = MenuConfig::instance();
  if (type_ == Type::kHighlighted || is_alerted_ ||
      (paint_as_selected && selected_color_id_.has_value())) {
    SkColor color = gfx::kPlaceholderColor;
    ui::ColorProvider* color_provider = GetColorProvider();
    if (type_ == Type::kHighlighted || selected_color_id_.has_value()) {
      const ui::ColorId color_id = selected_color_id_.value_or(
          paint_as_selected ? ui::kColorMenuItemBackgroundSelected
                            : ui::kColorMenuItemBackgroundHighlighted);
      color = color_provider->GetColor(color_id);
    } else {
      const auto* animation = GetMenuController()->GetAlertAnimation();
      color = gfx::Tween::ColorValueBetween(
          animation->GetCurrentValue(),
          color_provider->GetColor(ui::kColorMenuItemBackgroundAlertedInitial),
          color_provider->GetColor(ui::kColorMenuItemBackgroundAlertedTarget));
    }
    DCHECK_NE(color, gfx::kPlaceholderColor);
    canvas->FillRect(GetLocalBounds(), color);
  } else if (paint_as_selected) {
    gfx::Rect item_bounds = GetLocalBounds();
    if (type_ == Type::kActionableSubMenu) {
      if (submenu_area_of_actionable_submenu_selected_) {
        item_bounds = GetSubmenuAreaOfActionableSubmenu();
      } else {
        item_bounds.set_width(item_bounds.width() -
                              config.actionable_submenu_width - 1);
      }
    }
    AdjustBoundsForRTLUI(&item_bounds);
    ui::NativeTheme::MenuItemExtraParams params;
    params.corner_radius = 0;
    GetNativeTheme()->Paint(
        canvas->sk_canvas(), GetColorProvider(),
        ui::NativeTheme::kMenuItemBackground, ui::NativeTheme::kHovered,
        item_bounds, ui::NativeTheme::ExtraParams(params));
  }
}
CPP
rewrite "$src/ui/views/controls/menu/menu_item_view.cc" 'void MenuItemView::PaintBackground(' 'TMB paints square menu backgrounds over the full row bounds.' "$work/menu_background"
sed_changed "$src/ui/views/controls/menu/menu_config.cc" 's/separator_height = 17;/separator_height = 1;/; s/separator_spacing_height = 4;/separator_spacing_height = 0;/'
sed_changed "$src/ui/views/controls/menu/menu_config.h" 's/separator_height = 11;/separator_height = 1;/; s/separator_upper_height = 3;/separator_upper_height = 0;/; s/separator_lower_height = 4;/separator_lower_height = 0;/; s/separator_spacing_height = 3;/separator_spacing_height = 0;/'
for shape in Circle Pill FixedSizeCircle; do
  cat > "$work/highlight" <<CPP
std::optional<gfx::RRectF> ${shape}HighlightPathGenerator::GetRoundRect(
    const gfx::RectF& rect) {
  // TMB ${shape} button highlights fill the rectangular target.
  return gfx::RRectF(rect, 0);
}
CPP
  rewrite "$src/ui/views/controls/highlight_path_generator.cc" "std::optional<gfx::RRectF> ${shape}HighlightPathGenerator::GetRoundRect(" "TMB ${shape} button highlights fill the rectangular target." "$work/highlight"
done
sed_changed "$src/ui/views/controls/highlight_path_generator.h" 's/^  const int radius_;/  [[maybe_unused]] const int radius_;/'

# Keep the original Settings frontend, removing feature controls and promotions.
sed_changed "$src/content/public/browser/webui_config_map.cc" '/^    if (host == "settings" && url.path() != "\/" &&$/,+1c\    // TMB keeps the original Settings router for its remaining subpages.'
visibility="$src/chrome/browser/resources/settings/page_visibility.ts"
sed_changed "$visibility" 's/safetyHub: true,/safetyHub: false,/'
settings_html="$src/chrome/browser/resources/settings/settings.html"
sed_changed "$settings_html" 's/<meta name="color-scheme" content="light dark">/<meta name="color-scheme" content="dark">/'
if ! grep -Fq 'TMB Settings starts with a dark background.' "$settings_html"; then
  sed_changed "$settings_html" '/    html {/a\      /* TMB Settings starts with a dark background. */\n      background: #202124;\n      color-scheme: dark;'
fi
css="$src/chrome/browser/resources/settings/appearance_page/appearance_page.css"
if ! grep -Fq 'TMB removed appearance controls' "$css"; then
  cat >> "$css" <<'CSS'

/* TMB removed appearance controls; the remaining native Settings stay intact. */
#themeRow, #colorSchemeModeRow, #toolbarRow, #showBookmarksBar,
#bookmarksBarVisibilityDropdown, #tabStripPosition,
#showVerticalTabsExpandOnHover, #showOrganizerPanelButton,
#showEverythingMenuButton, #tabScrollAutoShowOnOverflow,
#showTabSearchButton, #showSavedTabGroups, #autoPinNewTabGroups,
#hoverCardOption, #tabHoverCardImages, #tabHoverCardMemoryUsage,
#hoverCardMemoryUsageToggle, #hoverCardImagesToggle, #sidePanelPosition,
settings-toggle-button[pref-key^='bookmark'],
settings-toggle-button[pref-key*='tab_group'] {
  display: none !important;
}
CSS
fi
if ! grep -Fq '#hoverCardMemoryUsageToggle,' "$css"; then
  sed_changed "$css" '/#hoverCardOption, #tabHoverCardImages, #tabHoverCardMemoryUsage,/a\#hoverCardMemoryUsageToggle, #hoverCardImagesToggle, #sidePanelPosition,'
fi
sed '/TMB removed appearance controls/,$s/, /,\n/g' "$css" > "$work/edit"
copy_changed "$work/edit" "$css"
security_css="$src/chrome/browser/resources/settings/privacy_page/security/security_page.css"
if ! grep -Fq 'TMB local security has no Google protection controls' "$security_css"; then
  cat >> "$security_css" <<'CSS'

/* TMB local security has no Google protection controls or DNS selectors. */
#safeBrowsingSection,
#bundlesRadioGroup,
#safeBrowsingRow,
#safeBrowsingRadioGroup,
#standardProtectionDescContainer,
#enhancedProtectionDescContainer,
#passwordsLeakToggle,
#secureDnsV2Row,
#secureDnsRow,
#secureDnsSettingOld,
#secureDnsSettingNew,
settings-secure-dns,
#advancedProtectionProgramLinkRow,
#advancedProtectionProgramLink,
#improveSecurity,
#safeBrowsingReportingToggle,
#safeBrowsingExtendedReportingControl {
  display: none !important;
}
CSS
fi
html="$src/chrome/browser/resources/settings/privacy_page/security/security_page.html.ts"
if ! grep -Fq 'id="tmbSecureDns"' "$html"; then
  awk '
    /<\/settings-subpage>/ {
      print "  <div id=\"tmbSecureDns\" class=\"cr-row\">";
      print "    <div class=\"flex cr-padded-text\">Secure DNS: 1.1.1.1 (Cloudflare)</div>";
      print "  </div>";
    }
    { print }
  ' "$html" > "$work/edit"
  copy_changed "$work/edit" "$html"
fi

# Inline product marks remove channel-dependent and missing SVG-resource URLs.
cat > "$work/logo" <<'SVG'
<svg id="product-logo" width="24" height="24" viewBox="0 0 375 375" role="presentation">
  <g fill="currentColor">
    <path d="M43 43h289v45H209v244h-42V88H43z"></path>
    <path d="M43 131h289v45H85v36h124v45H85v35h247v45H43z"></path>
  </g>
</svg>
SVG
for file in "$src/ui/webui/resources/cr_elements/cr_toolbar/cr_toolbar.html.ts" "$src/ui/webui/resources/cr_elements/cr_drawer/cr_drawer.html.ts"; do
  if grep -Fq '<picture>' "$file"; then
    awk -v body="$work/logo" '
      /<picture>/ { while((getline line<body)>0) print line; close(body); skip=1; next }
      skip && /<\/picture>/ { skip=0; next }
      skip { next }
      { print }
      END { if(skip) exit 3 }
    ' "$file" > "$work/edit"
    copy_changed "$work/edit" "$file"
  fi
done
about="$src/chrome/browser/resources/settings/about_page/about_page.html.ts"
if grep -Fq '<img id="productLogo"' "$about"; then
  awk '
    /<img id="productLogo"/ {
      print "    <svg id=\"productLogo\" @click=\"${this.onProductLogoClick_}\"";
      print "        width=\"32\" height=\"32\" viewBox=\"0 0 375 375\" role=\"presentation\">";
      print "      <g fill=\"currentColor\">";
      print "        <path d=\"M43 43h289v45H209v244h-42V88H43z\"></path>";
      print "        <path d=\"M43 131h289v45H85v36h124v45H85v35h247v45H43z\"></path>";
      print "      </g>";
      print "    </svg>";
      skip=1; next;
    }
    skip && /role="presentation">/ { skip=0; next }
    skip { next }
    { print }
  ' "$about" > "$work/edit"
  copy_changed "$work/edit" "$about"
fi
sed_changed "$src/chrome/browser/resources/settings/about_page/about_page.ts" 's/productLogo: HTMLImageElement/productLogo: SVGSVGElement/'
for file in "$src/chrome/app/vector_icons/chrome_product.icon" "$src/components/omnibox/browser/vector_icons/chrome_product.icon" "$src/components/vector_icons/chromium/product_refresh.icon" "$src/components/omnibox/browser/vector_icons/product_chrome_refresh_old.icon" "$src/components/omnibox/browser/vector_icons/product_old.icon" "$src/ui/message_center/vector_icons/chrome_product.icon" "$src/ui/message_center/vector_icons/product_old.icon"; do
  if [[ -f "$file" ]]; then copy_changed "$root/assets/tmb/icons/tmb-product.icon" "$file"; fi
done
"$root/scripts/qr_branding_tmb.sh" "$src"

# A browser launch ignores all external arguments. Only real Chromium child
# process types keep the internally generated arguments they need to run.
chrome_main="$src/chrome/app/chrome_main.cc"
cat > "$work/browser_args" <<'CPP'
  // TMB ignores browser-process command-line arguments.
#if !defined(TMB_BROWSER_FIXTURE)
  const char* tmb_browser_argv[4];
  bool tmb_is_subprocess = false;
  for (int i = 1; i < argc; ++i) {
    // SAFETY: argc and argv are supplied by the process entrypoint.
    const std::string_view arg(UNSAFE_BUFFERS(argv[i]));
    if (arg.starts_with("--type=")) {
      const auto type = arg.substr(7);
      if (type == "renderer" || type == "gpu-process" ||
          type == "utility" || type == "zygote") {
        tmb_is_subprocess = true;
        break;
      }
    }
  }
  if (!tmb_is_subprocess) {
    tmb_browser_argv[0] = argv[0];
    tmb_browser_argv[1] = "--disable-features=InitialWebUI,WebUIToolbarProcessOverheadExperiment";
    tmb_browser_argv[2] = "--disable-component-update";
    tmb_browser_argv[3] = "--disable-extensions";
    argc = 4;
    argv = tmb_browser_argv;
  }
#endif  // !defined(TMB_BROWSER_FIXTURE)
CPP
awk -v body="$work/browser_args" '
  /\/\/ TMB ignores browser-process command-line arguments\./ {
    while((getline line<body)>0) print line; close(body); skip=1; done=1; next;
  }
  skip && /^#endif  \/\/ BUILDFLAG\(IS_LINUX\)/ { skip=0; print; next }
  skip { next }
  { print }
  END { if(!done || skip) exit 3 }
' "$chrome_main" > "$work/edit"
copy_changed "$work/edit" "$chrome_main"

# Readable setup checks; no state manifest is used.
grep -Fq 'TMB removes the More tools menu entry.' "$menu"
grep -Fq 'TMB removes the More tools action-menu entry.' "$manager"
grep -Fq 'TMB suppresses MaybeShowPromo and' "$promo"
grep -Fq 'safetyHub: false,' "$visibility"
grep -Fq 'productLogo: SVGSVGElement' "$src/chrome/browser/resources/settings/about_page/about_page.ts"

# Suppress the WebUI tooltip implementation and all New badges too.
for css in "$src/ui/webui/resources/cr_elements/cr_tooltip/cr_tooltip.css" "$src/ui/webui/resources/cr_elements/policy/cr_tooltip_icon.css" "$src/ui/webui/resources/cr_components/help_bubble/help_bubble.css" "$src/ui/webui/resources/cr_components/help_bubble/new_badge.css"; do
  if ! grep -Fq 'TMB never renders WebUI tooltips.' "$css"; then
    awk '
      /\/\* TMB suppresses WebUI help tooltips\. \*\// { next }
      /^:host \{ display: none !important; \}$/ { next }
      !done && /^:host \{/ {
        print;
        print "  /* TMB never renders WebUI tooltips. */";
        print "  display: none !important;";
        done=1; in_host=1; next;
      }
      in_host && /^[[:space:]]*display:/ { next }
      in_host && /^}/ { in_host=0 }
      { print }
      END {
        if(!done) {
          print "";
          print ":host {";
          print "  /* TMB never renders WebUI tooltips. */";
          print "  display: none !important;";
          print "}";
        }
      }
    ' "$css" > "$work/edit"
    copy_changed "$work/edit" "$css"
  fi
  awk '/^:host \{/ && previous != "" { print "" } { print; previous=$0 }' "$css" > "$work/edit"
  copy_changed "$work/edit" "$css"
done
cat > "$work/new_badge" <<'CPP'
DisplayNewBadge NewBadgeControllerImpl::MaybeShowNewBadge(
    const base::Feature&) {
  // TMB suppresses every feature New badge at the shared controller.
  return DisplayNewBadge();
}
CPP
rewrite "$src/components/user_education/common/new_badge/new_badge_controller.cc" 'DisplayNewBadge NewBadgeControllerImpl::MaybeShowNewBadge(' 'TMB suppresses every feature New badge' "$work/new_badge"
cat > "$work/vertical" <<'CPP'
bool VerticalTabStripStateControllerImpl::ShouldDisplayVerticalTabs() const {
  // TMB has only the minimal horizontal tab strip.
  return false;
}
CPP
rewrite "$src/chrome/browser/ui/tabs/vertical_tab_strip_state_controller_impl.cc" 'bool VerticalTabStripStateControllerImpl::ShouldDisplayVerticalTabs() const {' 'TMB has only the minimal horizontal tab strip' "$work/vertical"

# Experiments for removed systems cannot reintroduce their UI from tmb://flags.
flags="$src/chrome/browser/about_flags.cc"
if ! grep -Fq 'TMB omits experiments for removed features and recommendations.' "$flags"; then
  cat > "$work/flags" <<'CPP'
  // TMB omits experiments for removed features and recommendations.
  const std::string_view tmb_name(entry.internal_name);
  for (const std::string_view fragment : {
      "ai-", "-ai", "glic", "gemini", "compose", "lens", "bookmark",
      "tab-group", "tab-search", "vertical-tab", "read-anything", "reading",
      "read-mode", "read-aloud", "listen", "translate", "autofill", "password", "extension", "print",
      "history-embedding", "history-cluster", "optimization-guide",
      "on-device", "contextual-task", "private-ai", "webui-omnibox",
      "webui-toolbar", "privacy-sandbox", "safe-browsing", "default-browser",
      "customize-chrome", "chrome-labs", "iph", "promo", "help-bubble", "tips",
      "new-badge"}) {
    if (tmb_name.find(fragment) != std::string_view::npos) return true;
  }
CPP
  awk -v body="$work/flags" '
    /^bool ShouldSkipConditionalFeatureEntry\(/ { in_function=1 }
    { print }
    in_function && /const FeatureEntry& entry\) \{/ {
      while((getline line<body)>0) print line; close(body); in_function=0; done=1;
    }
    END { if(!done) exit 3 }
  ' "$flags" > "$work/edit"
  copy_changed "$work/edit" "$flags"
fi
"$root/scripts/orange_tmb.sh" "$src"
"$root/scripts/finish_ui_tmb.sh" "$src"
node "$root/scripts/patch-tmb-source.cjs" screenCapture "$src"
node "$root/scripts/patch-tmb-source.cjs" pageInfo "$src"
node "$root/scripts/patch-tmb-source.cjs" settingsContent "$src"
node "$root/scripts/patch-tmb-source.cjs" downloads "$src"
"$root/scripts/refine_browser_tmb.sh" "$src"
"$root/scripts/dialogs_languages_tmb.sh" "$src"
"$root/scripts/toolbar_colors_tmb.sh" "$src"
"$root/scripts/audit_settings_tmb.sh" "$src"
"$root/scripts/shields_drm_tmb.sh" "$src"
"$root/scripts/remove_dino_tmb.sh" "$src"
"$root/scripts/tab_closing_responsive_tmb.sh" "$src"
printf 'TMB final UI exclusions applied: no tips, promotions, More tools buttons, or removed-feature controls.\n'
"$root/scripts/local_security_tmb.sh" "$src"
"$root/scripts/performance_fonts_tmb.sh" "$src"
"$root/scripts/desktop_cleanup_tmb.sh" "$src"
"$root/scripts/history_popup_tmb.sh" "$src"
"$root/scripts/restore_session_tmb.sh" "$src"
"$root/scripts/repair_omnibox_tmb.sh" "$src"
"$root/scripts/internal_pages_omnibox_tmb.sh" "$src"
"$root/scripts/remove_passkeys_and_internal_urls_tmb.sh" "$src"
"$root/scripts/content_shields_tmb.sh" "$src"
"$root/scripts/frame_downloads_tmb.sh" "$src"
"$root/scripts/hover_events_tmb.sh" "$src"
"$root/scripts/controls_scrollbars_tmb.sh" "$src"
"$root/scripts/button_contrast_tmb.sh" "$src"
"$root/scripts/instant_hover_tmb.sh" "$src"
"$root/scripts/tab_audio_hover_contrast_tmb.sh" "$src"
"$root/scripts/port_policy_tmb.sh" "$src"
"$root/scripts/remove_devtools_tmb.sh" "$src"
"$root/scripts/tab_modal_position_tmb.sh" "$src"
"$root/scripts/remove_toolbar_separator_tmb.sh" "$src"
"$root/scripts/window_identity_tmb.sh" "$src"
"$root/scripts/app_menu_block_tmb.sh" "$src"
"$root/scripts/omnibox_icons_tmb.sh" "$src"
"$root/scripts/shields_database_update_tmb.sh" "$src"
