#!/usr/bin/env bash
# TMB minimal browser UI and local privacy controls, reapplied on a fresh clone.
# Source patches use shell tools; shared SVG markup is prepared with Node.js.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB MINIMAL' "$0" "$@"
fi
src="${1:?usage: minimal_tmb.sh chromium-src}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
assets="$root/assets/tmb"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

need() { [[ -f "$1" ]] || { printf 'Missing source: %s\n' "$1" >&2; exit 1; }; }
copy_changed() { need "$1"; if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
include() {
  local file="$1" header="$2"
  need "$file"
  grep -Fq "#include \"$header\"" "$file" && return 0
  awk -v header="$header" 'BEGIN{done=0} /^#include/ && !done {print "#include \"" header "\"";done=1} {print} END{if(!done)exit 3}' "$file" > "$work/edit"
  cp "$work/edit" "$file"
}
insert() {
  local file="$1" anchor="$2" marker="$3" snippet="$4"
  need "$file"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v snippet="$snippet" '
    !done && index($0,anchor) {print;while((getline line < snippet)>0)print line;close(snippet);done=1;next}
    {print} END{if(!done)exit 3}
  ' "$file" > "$work/edit"
  cp "$work/edit" "$file"
}
rewrite() {
  local file="$1" anchor="$2" marker="$3" snippet="$4"
  need "$file"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v snippet="$snippet" '
    !done && index($0,anchor) {while((getline line < snippet)>0)print line;close(snippet);done=1;skip=1;next}
    skip {if($0 ~ /^}/)skip=0;next}
    {print} END{if(!done||skip)exit 3}
  ' "$file" > "$work/edit"
  cp "$work/edit" "$file"
}

# TMB does not show Chromium's source-only placeholder EULA on first launch.
eula_dialog="$src/chrome/browser/first_run/first_run_internal_linux.cc"
rewrite_function() {
  local file="$1" signature="$2" marker="$3" snippet="$4"
  need "$file"
  grep -Fq "$marker" "$file" && return 0
  awk -v signature="$signature" -v snippet="$snippet" '
    !found && index($0, signature) == 1 {
      opens = gsub(/[{]/, "&", $0)
      closes = gsub(/[}]/, "&", $0)
      depth = opens - closes
      while ((getline line < snippet) > 0) print line
      close(snippet)
      found = 1
      if (depth > 0) skip = 1; else done = 1
      next
    }
    skip {
      opens = gsub(/[{]/, "&", $0)
      closes = gsub(/[}]/, "&", $0)
      depth += opens - closes
      if (depth <= 0) { skip = 0; done = 1 }
      next
    }
    { print }
    END { if (!found || !done || skip) exit 3 }
  ' "$file" > "$work/edit"
  cp "$work/edit" "$file"
}
cat > "$work/eula" <<'CPP'
bool ShowEulaDialog() {
  // TMB skips the placeholder EULA for its standalone build.
  return true;
}
CPP
rewrite_function "$eula_dialog" 'bool ShowEulaDialog() {' 'TMB skips the placeholder EULA for its standalone build.' "$work/eula"
sed -i '/^constexpr const char kEulaSentinelFile\[\] = "EULA Accepted";$/d; /^\/\/ This must match kEulaSentinelFile/d; /^namespace {$/d; /^}  \/\/ namespace$/d' "$eula_dialog"

# Experimental WebUI toolbar features can be enabled by Chromium field trials.
# TMB always uses its native toolbar and address bar.
ui_features="$src/chrome/browser/ui/ui_features.cc"
need "$ui_features"
sed -i 's/^bool IsProcessOverheadExperimentActive()/[[maybe_unused]] bool IsProcessOverheadExperimentActive()/' "$ui_features"
for function_name in \
  IsWebUIReloadButtonEnabled IsWebUIHomeButtonEnabled \
  IsWebUIBatterySaverButtonEnabled IsWebUIAppMenuButtonEnabled \
  IsWebUIBackForwardButtonEnabled IsWebUIPinnedToolbarActionsEnabled \
  IsWebUIExtensionsContainerEnabled IsWebUISplitTabsButtonEnabled \
  IsWebUIAvatarButtonEnabled IsWebUIMediaButtonEnabled \
  IsWebUIPerformanceInterventionButtonEnabled IsWebUILocationBarEnabled \
  IsWebUIToolbarEnabled IsWebUIToolbarFullyEnabled; do
  cat > "$work/disabled_feature" <<CPP
bool $function_name() {
  // TMB disables WebUI feature $function_name.
  return false;
}
CPP
  rewrite_function "$ui_features" "bool $function_name() {" "TMB disables WebUI feature $function_name." "$work/disabled_feature"
done

# Do not prewarm the unsupported toolbar WebUI during browser startup.
# Do not prewarm the unsupported toolbar WebUI during browser startup.
manager="$src/chrome/browser/ui/waap/initial_web_ui_manager.cc"
if ! grep -Fq 'TMB uses its native toolbar and does not prewarm Chromium toolbar WebUI.' "$manager" || grep -Fq 'features::kWebUIToolbarProcessOverheadExperiment' "$manager"; then
  cat > "$work/manager" <<'CPP'
InitialWebUIManager::InitialWebUIManager(BrowserWindowInterface* browser)
    : is_initial_web_ui_pending_(false),
      scoped_data_holder_(browser->GetUnownedUserDataHost(), *this),
      metrics_manager_(InitialWebUIWindowMetricsManager::From(browser)) {
  // TMB uses its native toolbar and does not prewarm Chromium toolbar WebUI.
}
CPP
  awk -v snippet="$work/manager" '
    !skip && index($0, "InitialWebUIManager::InitialWebUIManager(BrowserWindowInterface* browser)") == 1 {
      while ((getline line < snippet) > 0) print line
      close(snippet)
      skip = 1
      next
    }
    skip && index($0, "InitialWebUIManager::~InitialWebUIManager() = default;") == 1 {
      skip = 0; done = 1; print; next
    }
    !skip { print }
    END { if (!done) exit 3 }
  ' "$manager" > "$work/edit"
  cp "$work/edit" "$manager"
fi
profile_service="$src/chrome/browser/ui/waap/initial_webui_profile_service.cc"
cat > "$work/prewarm" <<'CPP'
void InitialWebUIProfileService::PrewarmWebUI() {
  // TMB does not prewarm Chromium toolbar WebUI.
}
CPP
rewrite_function "$profile_service" 'void InitialWebUIProfileService::PrewarmWebUI() {' 'TMB does not prewarm Chromium toolbar WebUI.' "$work/prewarm"

# Keep the native location bar and never instantiate Chromium's WebUI toolbar.
toolbar_view="$src/chrome/browser/ui/views/toolbar/toolbar_view.cc"
need "$toolbar_view"
if ! grep -Fq 'TMB always uses its native location bar.' "$toolbar_view"; then
  awk '
    $0 == "  std::unique_ptr<LocationBarView> location_bar_view;" && !done {
      print "  // TMB always uses its native location bar.";
      print "  std::unique_ptr<LocationBarView> location_bar_view =";
      print "      std::make_unique<LocationBarView>(";
      print "          browser_, browser_->GetProfile(),";
      print "          chrome::BrowserCommandController::From(browser_), this,";
      print "          display_mode_ != DisplayMode::kNormal);";
      skip = 1;
      next
    }
    skip && $0 == "  // Make sure the toolbar shows by default." {
      skip = 0; done = 1; print; next
    }
    !skip { print }
    END { if (!done) exit 3 }
  ' "$toolbar_view" > "$work/edit"
  cp "$work/edit" "$toolbar_view"
fi
if ! grep -Fq 'TMB omits the experimental WebUI toolbar.' "$toolbar_view"; then
  awk '
    !skip && $0 == "  if (base::FeatureList::IsEnabled(" {
      if (getline condition > 0 && condition == "          features::kWebUIToolbarProcessOverheadExperiment)) {") {
        print "  // TMB omits the experimental WebUI toolbar.";
        skip = 1;
        next
      }
      print;
      if (condition != "") print condition;
      next
    }
    skip && $0 == "  if (!features::IsWebUIReloadButtonEnabled() ||" {
      skip = 0; done = 1; print; next
    }
    !skip { print }
    END { if (!done) exit 3 }
  ' "$toolbar_view" > "$work/edit"
  cp "$work/edit" "$toolbar_view"
fi

aim_features="$src/chrome/browser/ui/omnibox/omnibox_next_features.cc"
need "$aim_features"
# Use Chromium's native suggestion popup. The experimental WebUI presenter
# currently crashes while loading its custom-scheme WebContents in TMB.
sed -i 's/BASE_FEATURE(kWebUIOmniboxPopup, ENABLED);/BASE_FEATURE(kWebUIOmniboxPopup, DISABLED);/' "$aim_features"
cat > "$work/webui_popup_disabled" <<'CPP'
bool IsWebUIOmniboxPopupEnabled() {
  // TMB uses the native omnibox suggestion popup.
  return false;
}
CPP
rewrite_function "$aim_features" 'bool IsWebUIOmniboxPopupEnabled() {' 'TMB uses the native omnibox suggestion popup.' "$work/webui_popup_disabled"

# TMB removes the AIM/AI omnibox popup. Its WebUI presenter is unsupported by
# the standalone browser and was being constructed during every window startup.
aim_features="$src/chrome/browser/ui/omnibox/omnibox_next_features.cc"
need "$aim_features"
sed -i 's/BASE_FEATURE(kWebUIOmniboxAimPopup, ENABLED);/BASE_FEATURE(kWebUIOmniboxAimPopup, DISABLED);/' "$aim_features"
cat > "$work/aim_disabled" <<'CPP'
bool IsAimPopupFeatureEnabled() {
  // TMB removes the AIM/AI omnibox popup.
  return false;
}
CPP
rewrite_function "$aim_features" 'bool IsAimPopupFeatureEnabled() {' 'TMB removes the AIM/AI omnibox popup.' "$work/aim_disabled"

# TMB removes the Tab Search bubble: its top-chrome WebUI page is unsupported.
tab_search_host="$src/chrome/browser/ui/views/tab_search_bubble_host.cc"
if ! grep -Fq 'TMB has no Tab Search WebUI bubble.' "$tab_search_host"; then
  cat > "$work/no_tab_search" <<'CPP'
bool TabSearchBubbleHost::ShowTabSearchBubble(
    bool /*triggered_by_keyboard_shortcut*/) {
  // TMB has no Tab Search WebUI bubble.
  return false;
}
CPP
  awk -v snippet="$work/no_tab_search" '
    !skip && index($0, "bool TabSearchBubbleHost::ShowTabSearchBubble(") == 1 {
      while ((getline line < snippet) > 0) print line
      close(snippet)
      skip = 1
      next
    }
    skip && index($0, "void TabSearchBubbleHost::CloseTabSearchBubble() {") == 1 {
      skip = 0
      done = 1
      print
      next
    }
    !skip { print }
    END { if (!done) exit 3 }
  ' "$tab_search_host" > "$work/edit"
  cp "$work/edit" "$tab_search_host"
fi

tab_combo="$src/chrome/browser/ui/views/tabs/shared/tab_strip_combo_button.cc"
cat > "$work/no_tab_search_buttons" <<'CPP'
void TabStripComboButton::UpdateButtonsVisibility() {
  // TMB hides both tab search controls even before BrowserActions exists.
  if (start_button_) start_button_->SetVisible(false);
  if (end_button_) end_button_->SetVisible(false);
  if (!browser_ || !BrowserActions::From(browser_)) return;
  if (auto* item = GetStartButtonActionItem()) item->SetVisible(false);
  if (auto* item = GetEndButtonActionItem()) item->SetVisible(false);
}
CPP
rewrite_function "$tab_combo" 'void TabStripComboButton::UpdateButtonsVisibility() {' 'TMB hides both tab search controls even before BrowserActions exists.' "$work/no_tab_search_buttons"

# Transparent product art, including the shared Settings/Downloads/History logo.
copy_changed "$assets/icons/tmb-24.svg" "$src/ui/webui/resources/images/chrome_logo.svg"
copy_changed "$assets/icons/tmb-24-mono.svg" "$src/ui/webui/resources/images/chrome_logo_dark.svg"
toolbar_html="$src/ui/webui/resources/cr_elements/cr_toolbar/cr_toolbar.html.ts"
sed -i 's|tmb://theme/current-channel-logo|tmb://theme/tmb-product-logo|g; s|chrome://theme/current-channel-logo|tmb://theme/tmb-product-logo|g' "$toolbar_html"

# Keep Chromium's native Settings frontend and its normal build target. TMB
# hides only the Settings sections requested for removal below.
copy_changed "$assets/new_tab.html" "$src/chrome/browser/resources/new_tab_page_third_party/new_tab_page_third_party.html"

settings_visibility="$src/chrome/browser/resources/settings/page_visibility.ts"
settings_routes="$src/chrome/browser/resources/settings/route.ts"
settings_menu="$src/chrome/browser/resources/settings/settings_menu/settings_menu.html"
settings_build="$src/chrome/browser/resources/settings/BUILD.gn"
settings_ui="$src/chrome/browser/ui/webui/settings/settings_ui.cc"
need "$settings_visibility"
need "$settings_routes"
need "$settings_menu"
need "$settings_build"
need "$settings_ui"
# A restored upstream Settings frontend can reintroduce chrome:// imports after
# the one-time scheme rename. Keep every compiled Settings resource on tmb://.
settings_scheme_files="$(find "$src/chrome/browser/resources/settings" -type f \
  \( -name '*.html' -o -name '*.ts' -o -name '*.js' -o -name '*.mjs' \
     -o -name '*.css' -o -name '*.json' -o -name '*.grd' -o -name '*.grdp' \
     -o -name '*.mojom' \) \
  -not -path '*/test/*' -not -path '*/tests/*' \
  -exec grep -l 'chrome://' {} + || true)"
if [[ -n "$settings_scheme_files" ]]; then
  while IFS= read -r file; do sed -i 's|chrome://|tmb://|g' "$file"; done <<< "$settings_scheme_files"
fi
# TypeScript emits a few generated Mojo imports with the Chromium resource
# scheme. Resolve those from the shared generated resource tree while keeping
# the Settings bundle's runtime SkColor import on TMB's scheme.
if ! grep -Fq 'TMB Settings bundle resolves generated resource imports.' "$settings_build"; then
  awk '
    !replacing && /optimize_webui_excludes[[:space:]]*=/ {
      print "    # TMB Settings bundle resolves generated resource imports.";
      print "    optimize_webui_excludes = [ \"tmb://resources/mojo/skia/public/mojom/skcolor.mojom-webui.js\", \"tmb://resources/js/cr.js\" ]";
      print "    optimize_webui_external_paths = [";
      print "      \"chrome://resources|\" + rebase_path(\"$root_gen_dir/ui/webui/resources/tsc\", root_build_dir),";
      print "      \"/shared/settings|\" + rebase_path(\"$root_gen_dir/chrome/browser/resources/settings_shared/tsc\", root_build_dir),";
      print "    ]";
      replacing = 1;
      next;
    }
    replacing {
      if ($0 ~ /root_build_dir\)[[:space:]]*\]/) replacing = 0;
      next;
    }
    { print }
  ' "$settings_build" > "$work/settings_build"
  copy_changed "$work/settings_build" "$settings_build"
fi
rollup_plugin="$src/ui/webui/resources/tools/rollup_plugin.mjs"
need "$rollup_plugin"
if ! grep -Fq 'TMB rewrites legacy shared-resource imports.' "$rollup_plugin"; then
  sed -i '/    resolveId(source, origin) {/i\    renderChunk(code) {\n      // TMB rewrites legacy shared-resource imports.\n      if (hostUrl !== "tmb://settings/") return null;\n      return code.replaceAll("chrome://resources/", "tmb://resources/");\n    },\n' "$rollup_plugin"
fi
if ! grep -Fq 'TMB resolves legacy and scheme-relative JavaScript resource URLs before bundling.' "$rollup_plugin"; then
  sed -i '/    resolveId(source, origin) {/a\      // TMB resolves legacy and scheme-relative JavaScript resource URLs before bundling.\n      if (hostUrl === "tmb://settings/" && source.startsWith("chrome://resources/")) {\n        source = source.replace("chrome://resources/", "tmb://resources/");\n      }\n      if (hostUrl === "tmb://settings/" && source.startsWith("//resources/js/")) {\n        source = source.replace("//resources/js/", "tmb://resources/js/");\n      }' "$rollup_plugin"
fi
if ! grep -Fq 'search?: boolean;' "$settings_visibility"; then
  sed -i '/  reset?: boolean;/a\  search?: boolean;' "$settings_visibility"
fi
if ! grep -Fq 'TMB keeps the original Settings page and hides selected sections.' "$settings_visibility"; then
  sed -i "/  if (!loadTimeData.getBoolean('isGuest')) {/,/  }/c\  if (!loadTimeData.getBoolean('isGuest')) {\n    // TMB keeps the original Settings page and hides selected sections.\n    return {a11y: false, ai: false, autofill: false, people: false, search: false, yourSavedInfo: false};\n  }" "$settings_visibility"
  sed -i '/return {a11y:/! s/people: false,/people: false,\n    search: false,/' "$settings_visibility"
fi
if ! grep -Fq 'TMB hides the search settings route.' "$settings_routes"; then
  awk '
    index($0, "const visibility = pageVisibility || {};") { next }
    index($0, "  // Search page.") {
      print "  const visibility = pageVisibility || {};";
      print;
      print "  // TMB hides the search settings route.";
      print "  if (visibility.search !== false) {";
      print "    r.SEARCH = r.BASIC.createSection(";
      print "        \047/search\047, \047search\047, loadTimeData.getString(\047searchPageTitle\047));";
      print "    if (!loadTimeData.getBoolean(\047searchSettingsUpdate\047)) {";
      print "      r.SEARCH_ENGINES = r.SEARCH.createChild(\047/searchEngines\047);";
      print "    }";
      print "  }";
      for (i = 0; i < 5; i++) if ((getline line) <= 0) exit 3;
      next
    }
    { print }
  ' "$settings_routes" > "$work/routes"
  copy_changed "$work/routes" "$settings_routes"
fi
if ! grep -Fq 'hidden="[[!pageVisibility_.search]]"' "$settings_menu"; then
  sed -i 's|<a role="menuitem" id="search" href="/search" class="cr-nav-menu-item">|<a role="menuitem" id="search" href="/search" hidden="[[!pageVisibility_.search]]" class="cr-nav-menu-item">|' "$settings_menu"
fi
# This helper runs outside createRoutes(), so read the imported visibility map.
sed -i 's/if (visibility\.safetyHub !== false)/if (pageVisibility?.safetyHub !== false)/' "$settings_routes"
if ! grep -Fq 'TMB removes the Privacy Guide route.' "$settings_ui"; then
  sed -i '/bool show_privacy_guide =/,/html_source->AddBoolean("showPrivacyGuide", show_privacy_guide);/c\  // TMB removes the Privacy Guide route.\n  html_source->AddBoolean("showPrivacyGuide", false);' "$settings_ui"
fi
sed -i "s/icon: 'settings20:chrome-product'/icon: 'settings20:security'/" "$src/chrome/browser/resources/settings/safety_hub/safety_hub_page.ts"

# Chrome command IDs are a stable interface in the pinned Chromium version.
# Keep menu indices intact: filter visibility and enabled state rather than
# deleting items that upstream observers reference by index.
commands="$src/ui/menus/tmb_commands.h"
cat > "$work/commands" <<'HEADER'
// TMB native menu and command exclusions; generated from chrome_command_ids.h.
#ifndef UI_MENUS_TMB_COMMANDS_H_
#define UI_MENUS_TMB_COMMANDS_H_
namespace ui {
inline bool TmbRemovedCommand(int id) {
  switch (id) {
HEADER
awk '$1=="#define" && $2 ~ /^IDC_/ && $3 ~ /^[0-9]+$/ &&
     $2 ~ /(BOOKMARK|TRANSLATE|PRINT|READING|READ_MODE|PASSWORD|AUTOFILL|TAB_GROUP|TAB_SEARCH|GROUP_TARGET_TAB|GROUP_UNGROUPED|PROFILE|GLIC|GEMINI|CONTEXTUAL_TASK|ROUTE_MEDIA|SAVE_PAGE|SAVE_AND_SHARE|CREATE_SHORTCUT|COPY_URL|SEND_TAB_TO_SELF|QRCODE|SCREENSHOT)/ &&
     $2 !~ /^IDC_DEBUG_PRINT/ && !seen[$3]++ {print "    case " $3 ":  // " $2}' "$src/chrome/app/chrome_command_ids.h" >> "$work/commands"
cat >> "$work/commands" <<'HEADER'
      return true;
    default: return false;
  }
}
}  // namespace ui
#endif
HEADER
copy_changed "$work/commands" "$commands"
include "$src/ui/menus/simple_menu_model.cc" 'ui/menus/tmb_commands.h'
cat > "$work/menu" <<'CPP'
  // TMB minimal command visibility.
  if (ui::TmbRemovedCommand(GetCommandIdAt(index))) return false;
CPP
insert "$src/ui/menus/simple_menu_model.cc" 'bool SimpleMenuModel::IsVisibleAt(size_t index) const {' 'TMB minimal command visibility' "$work/menu"
cat > "$work/menu_enabled" <<'CPP'
  // TMB minimal command enabled state.
  if (ui::TmbRemovedCommand(GetCommandIdAt(index))) return false;
CPP
insert "$src/ui/menus/simple_menu_model.cc" 'bool SimpleMenuModel::IsEnabledAt(size_t index) const {' 'TMB minimal command enabled state' "$work/menu_enabled"
include "$src/chrome/browser/ui/browser_command_controller.cc" 'ui/menus/tmb_commands.h'
cat > "$work/command" <<'CPP'
  // TMB rejects shortcuts and command dispatch for removed browser features.
  if (ui::TmbRemovedCommand(id)) return false;
CPP
insert "$src/chrome/browser/ui/browser_command_controller.cc" 'bool BrowserCommandController::IsCommandEnabled(int id) const {' 'TMB rejects shortcuts' "$work/command"

# Register FlagsUI in the current WebUI config map. The legacy factory still
# supplies the favicon but no longer creates the page.
flags_configs="$src/chrome/browser/ui/webui/chrome_web_ui_configs.cc"
cat > "$work/flags_config" <<'CPP'
  // TMB keeps the native tmb://flags page available.
  map.AddWebUIConfig(std::make_unique<FlagsUIConfig>());
CPP
insert "$flags_configs" 'map.AddWebUIConfig(std::make_unique<FamilyLinkUserInternalsUIConfig>());' 'TMB keeps the native tmb://flags page available.' "$work/flags_config"

# Page actions use a separate action model; hide all bookmark/reader/translate,
# AI and autofill/password chips, including restored or dynamically enabled ones.
actions="$src/chrome/browser/ui/tmb_removed_actions.h"
cat > "$work/actions" <<'HEADER'
#ifndef CHROME_BROWSER_UI_TMB_REMOVED_ACTIONS_H_
#define CHROME_BROWSER_UI_TMB_REMOVED_ACTIONS_H_
#include "chrome/browser/ui/actions/chrome_action_id.h"
inline bool TmbRemovedAction(actions::ActionId id) {
  switch (id) {
HEADER
awk '/^[[:space:]]*kAction[A-Za-z0-9_]+,[[:space:]]*$/ && /Bookmark|Translate|ReadAnything|ReadAloud|Listen|Passwords|Autofill|AddressesBubble|Payments|VirtualCard|FilledCard|AiMode|Glic|ContextualTasks|Lens|Wallet|AnchoredContextual|Multistep|SaveAndShare|SavePage|CreateShortcut|SharingHub|Screenshot|SendTabToSelf|QrCode|RouteMedia|CopyUrl/ {gsub(/[,[:space:]]/,"");print "    case " $0 ":"}' "$src/chrome/browser/ui/page_action/action_ids.h" >> "$work/actions"
awk '/^[[:space:]]*E\(kAction[A-Za-z0-9_]+/ {n=$0; sub(/^[[:space:]]*E\(/,"",n); sub(/[^A-Za-z0-9_].*/,"",n); if(n ~ /Bookmark|Translate|Print|Reading|Read|Listen|Password|Autofill|Address|Payments|VirtualCard|FilledCard|Ai|Glic|Contextual|Lens|Wallet|Profile|TabGroup|GroupTarget|GroupUngrouped|Extension|SearchEngines|SaveAndShare|SavePage|CreateShortcut|SharingHub|Screenshot|SendTabToSelf|QrCode|RouteMedia|CopyUrl/) print "    case " n ":"}' "$src/chrome/browser/ui/actions/chrome_action_id.h" >> "$work/actions"
cat >> "$work/actions" <<'HEADER'
    case kActionSidePanelShowBookmarks:
    case kActionSidePanelShowReadingList:
    case kActionPrint:
    case kActionBasicPrint:
    case kActionBookmarksSubmenu:
    case kActionBookmarkBarSubmenu:
    case kActionPasswordsAndAutofillSubmenu:
    case kActionReadingListSubmenu:
    case kActionProfileSubmenu:
    case kActionSavedTabGroupsSubmenu:
    case kActionExtensionsSubmenu:
    case kActionSaveAndShareSubmenu:
    case kActionRouteMedia:
    case kActionSavePage:
    case kActionCreateShortcut:
    case kActionCopyUrl:
    case kActionSendTabToSelf:
    case kActionQrCodeGenerator:
    case kActionSharingHubScreenshot:
    case kActionTakeScreenshot:
    case kActionUnfocusTabGroup:
    case kActionAddNewTabToGroup:
    case kActionCreateNewTabGroup:
    case kActionTabGroupOpenInBrowser:
    case kActionTabGroupOpenInNewWindow:
    case kActionTabGroupPin:
    case kActionTabGroupDelete:
    case kActionFocusNextTabGroup:
    case kActionFocusPrevTabGroup:
    case kActionCloseTabGroup:
    case kActionGroupUngroupedTabs:
    case kActionAddNewTabRecentGroup:
      return true;
    default: return false;
  }
}
#endif
HEADER
awk '!/^    case / || !seen[$0]++' "$work/actions" > "$work/actions.dedup"
cp "$work/actions.dedup" "$work/actions"
copy_changed "$work/actions" "$actions"
include "$src/chrome/browser/ui/page_action/page_action_model.cc" 'chrome/browser/ui/tmb_removed_actions.h'
cat > "$work/action" <<'CPP'
  // TMB hides removed page actions even when an upstream controller requests one.
  if (TmbRemovedAction(action_id_)) return false;
CPP
insert "$src/chrome/browser/ui/page_action/page_action_model.cc" 'bool PageActionModel::GetVisible() const {' 'TMB hides removed page actions' "$work/action"

# Reader and bookmark side panels cannot be opened by direct or restored actions.
cat > "$work/panels" <<'CPP'
  // TMB has no bookmarks or page-reading side panel.
  if (entry->key().id() == SidePanelEntry::Id::kBookmarks ||
      entry->key().id() == SidePanelEntry::Id::kReadingList ||
      entry->key().id() == SidePanelEntry::Id::kReadAnything) return false;
CPP
insert "$src/chrome/browser/ui/side_panel/side_panel_registry.cc" 'bool SidePanelRegistry::Register(std::unique_ptr<SidePanelEntry> entry) {' 'TMB has no bookmarks or page-reading' "$work/panels"

# Disable group capability; session restore already honors this capability and
# restores the individual tabs without group metadata.
sed -i 's/bool SupportsTabGroups() const { return group_model_.get() != nullptr; }/bool SupportsTabGroups() const { return false; }/' "$src/chrome/browser/ui/tabs/tab_strip_model.h"

# The native profile avatar must stay hidden in single-profile TMB.
sed -i 's/bool show_avatar_toolbar_button =/[[maybe_unused]] bool show_avatar_toolbar_button =/; s/avatar_->SetVisible(show_avatar_toolbar_button);/avatar_->SetVisible(false);/' "$src/chrome/browser/ui/views/toolbar/toolbar_view.cc"

# Every NTP spelling, including the non-Google third-party page, uses an empty
# omnibox with a normal search/address placeholder.
location_bar="$src/chrome/browser/ui/toolbar/chrome_location_bar_model_delegate.cc"
cat > "$work/ntp" <<'CPP'
  // TMB treats its blank third-party NTP as an empty address-bar page.
  content::NavigationEntry* tmb_entry = GetNavigationEntry();
  if (tmb_entry && !tmb_entry->IsViewSourceMode()) {
    const GURL& tmb_url = tmb_entry->GetURL();
    if (tmb_url.SchemeIs(content::kChromeUIScheme) &&
        (tmb_url.host() == "newtab" || tmb_url.host() == "new-tab-page" ||
         tmb_url.host() == "new-tab-page-third-party")) return false;
  }
CPP
insert "$location_bar" 'bool ChromeLocationBarModelDelegate::ShouldDisplayURL() const {' 'TMB treats its blank third-party NTP' "$work/ntp"
sed -i 's/tmb_url.host_piece()/tmb_url.host()/g; s/url.host_piece()/url.host()/g' "$location_bar"
cat > "$work/is_ntp" <<'CPP'
bool ChromeLocationBarModelDelegate::IsNewTabPage() const {
  // TMB recognizes the non-Google NTP as a new tab.
  const auto* entry = GetNavigationEntry();
  if (!entry || entry->IsInitialEntry()) return false;
  const auto& url = entry->GetURL();
  return url.SchemeIs(content::kChromeUIScheme) &&
      (url.host() == "newtab" || url.host() == "new-tab-page" ||
       url.host() == "new-tab-page-third-party");
}
CPP
rewrite "$location_bar" 'bool ChromeLocationBarModelDelegate::IsNewTabPage() const {' 'TMB recognizes the non-Google NTP' "$work/is_ntp"
cat > "$work/placeholder" <<'CPP'
  // TMB search/address placeholder.
  placeholder_text = u"Search or enter address";
  SetPlaceholderText(placeholder_text);
CPP
insert "$src/chrome/browser/ui/views/omnibox/omnibox_view_views.cc" '  SetPlaceholderText(placeholder_text);' 'TMB search/address placeholder' "$work/placeholder"

# Restrict internal WebUI surfaces, instead of only removing links to them.
cat > "$work/webui" <<'CPP'
  // TMB exposes only the internal pages used by this browser.
  if (url.SchemeIs("tmb") || url.SchemeIs("tmb-untrusted")) {
    const auto host = url.host();
    if (host != "settings" && host != "flags" && host != "gpu" &&
        host != "downloads" && host != "history" &&
        host != "newtab" && host != "new-tab-page" &&
        host != "new-tab-page-third-party" && host != "resources" &&
        host != "theme" && host != "favicon" && host != "favicon2") return nullptr;
  }
CPP
# The signature continues onto the next line; inject at its closing line.
insert "$src/content/public/browser/webui_config_map.cc" '                                       const GURL& url) {' 'TMB exposes only the internal pages' "$work/webui"
sed -i 's/url.host_piece()/url.host()/g' "$src/content/public/browser/webui_config_map.cc"

# Command-line pref stores precede user preferences. These values are therefore
# applied to existing profiles too, and cannot be reversed from Settings.
cat > "$work/prefs" <<'CPP'
  // TMB locked local privacy and removed-feature preferences.
  for (const auto* key : {
      "edit_bookmarks_enabled", "bookmark_bar.show_on_all_tabs",
      "translate.enabled", "credentials_enable_service",
      "credentials_enable_autosignin", "autofill.profile_enabled",
      "autofill.credit_card_enabled", "printing.enabled",
      "safebrowsing.enabled", "safebrowsing.enhanced",
      "safebrowsing.scout_reporting_enabled", "alternate_error_pages.enabled",
      "search.suggest_enabled", "spellcheck.use_spelling_service",
      "overscroll.history_navigation_enabled", "privacy_sandbox.m1.topics_enabled",
      "privacy_sandbox.m1.fledge_enabled", "privacy_sandbox.m1.ad_measurement_enabled",
      "privacy_sandbox.related_website_sets_enabled", "background_mode.enabled"}) {
    SetValue(key, base::Value(false), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  }
  SetValue("enable_do_not_track", base::Value(true), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  SetValue("profile.cookie_controls_mode", base::Value(1), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  SetValue("network_prediction_options", base::Value(2), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  SetValue("dns_over_https.mode", base::Value("secure"), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
  SetValue("dns_over_https.templates", base::Value("https://1.1.1.1/dns-query"), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);
CPP
insert "$src/chrome/browser/prefs/chrome_command_line_pref_store.cc" '  ApplyExplicitlyAllowedPortSwitch();' 'TMB locked local privacy' "$work/prefs"
# Lock final effective DNS config too, including managed/environment overrides.
cat > "$work/dns" <<'CPP'
    // TMB requires Cloudflare DoH; no plaintext DNS fallback.
    secure_dns_mode = net::SecureDnsMode::kSecure;
    doh_config = net::DnsOverHttpsConfig::FromStringLax("https://1.1.1.1/dns-query");
    fallback_doh_nameservers.clear();
CPP
insert "$src/chrome/browser/net/stub_resolver_config_reader.cc" '  if (update_network_service) {' 'TMB requires Cloudflare DoH' "$work/dns"
# Clipboard-copy confirmations are non-actionable; preserve meaningful toasts.
cat > "$work/toast" <<'CPP'
  // TMB shows only toasts that require a user action, never copy confirmations.
  return toast_registry_->GetToastSpecification(toast_id)->is_actionable();
CPP
# Insert after the full existing function is preferable to dead code: rewrite it.
cat > "$work/toast_function" <<'CPP'
bool ToastController::CanShowToast(ToastId toast_id) const {
  // TMB disables clipboard confirmation toasts.
  switch (toast_id) {
    case ToastId::kLinkCopied:
    case ToastId::kImageCopied:
    case ToastId::kLinkToHighlightCopied:
    case ToastId::kVideoFrameCopied:
    case ToastId::kCopiedToClipboard:
      return false;
    default: break;
  }
  if (static_cast<toasts::ToastAlertLevel>(
      g_browser_process->local_state()->GetInteger(prefs::kToastAlertLevel)) ==
      toasts::ToastAlertLevel::kActionable) {
    return toast_registry_->GetToastSpecification(toast_id)->is_actionable();
  }
  return true;
}
CPP
rewrite "$src/chrome/browser/ui/toasts/toast_controller.cc" 'bool ToastController::CanShowToast(ToastId toast_id) const {' 'TMB disables clipboard confirmation toasts' "$work/toast_function"

# Native Views shape providers: square tab, menu, dialog, chip and toolbar edges.
cat > "$work/radius1" <<'CPP'
int LayoutProvider::GetCornerRadiusMetric(Emphasis,
                                          const gfx::Size&) const {
  // TMB square UI: emphasis never changes the corner shape.
  return 0;
}
CPP
rewrite "$src/ui/views/layout/layout_provider.cc" 'int LayoutProvider::GetCornerRadiusMetric(Emphasis emphasis,' 'TMB square UI: emphasis' "$work/radius1"
cat > "$work/radius2" <<'CPP'
int LayoutProvider::GetCornerRadiusMetric(ShapeContextTokens,
                                          const gfx::Size&) const {
  // TMB square UI: shared shape tokens use zero radius.
  return 0;
}
CPP
rewrite "$src/ui/views/layout/layout_provider.cc" 'int LayoutProvider::GetCornerRadiusMetric(ShapeContextTokens id,' 'TMB square UI: shared shape tokens' "$work/radius2"
cat > "$work/menu_radius" <<'CPP'
int MenuConfig::CornerRadiusForMenu(const MenuController*) const {
  // TMB square native menus.
  return 0;
}
CPP
rewrite "$src/ui/views/controls/menu/menu_config.cc" 'int MenuConfig::CornerRadiusForMenu(const MenuController* controller) const {' 'TMB square native menus' "$work/menu_radius"
sed -i '/int TabStyle::GetTopCornerRadius() const {/,/^}/s/return 10;/return 0;/; /int TabStyle::GetBottomCornerRadius() const {/,/^}/s/return 12;/return 0;/' "$src/chrome/browser/ui/tabs/tab_style.cc"
sed -i '/case LayoutConstant::kLocationBarChildCornerRadius:/,+1s/return 12;/return 0;/; /case LayoutConstant::kToolbarDividerCornerRadius:/,+1s/return [0-9][0-9]*;/return 0;/; /case LayoutConstant::kVerticalTabCornerRadius:/,+1s/return 8;/return 0;/' "$src/chrome/browser/ui/layout_constants.cc"
sed -i 's/rounded_corners_ = radii;/rounded_corners_ = gfx::RoundedCornersF();/' "$src/ui/views/bubble/bubble_border.h"
# Internal HTML/CSS only. Website style rules are left under website control.
find "$src/chrome/browser/resources" "$src/ui/webui/resources" -type f \( -name '*.css' -o -name '*.html' -o -name '*.html.ts' \) -print0 | while IFS= read -r -d '' file; do
  if grep -q 'border\(-[a-z-]*\)\{0,1\}-radius:' "$file"; then
    awk -f "$assets/square_css.awk" "$file" > "$work/css"
    copy_changed "$work/css" "$file"
  fi
done

# Extract conservative, supported domain rules from pinned local filter lists.
for kind in always thirdparty exceptions; do : > "$work/$kind"; done
awk -v dir="$work" '
  /^\|\|/ || /^@@\|\|/ {
    line=$0; exception=(line ~ /^@@/); sub(/^@@/,"",line); sub(/^\|\|/,"",line);
    n=split(line,parts,"\\^"); if(n!=2)next;
    host=tolower(parts[1]); options=parts[2];
    if(host !~ /^[a-z0-9][a-z0-9.-]*\.[a-z][a-z]+$/)next;
    if(options=="")kind=(exception?"exceptions":"always");
    else if(!exception && options=="$third-party")kind="thirdparty";
    else next;
    print host >> (dir "/" kind);
  }
' "$assets/blocklists/easylist.txt" "$assets/blocklists/easyprivacy.txt"
for kind in always thirdparty exceptions; do LC_ALL=C sort -u "$work/$kind" > "$work/$kind.sorted"; done
cat > "$work/privacy" <<'HEADER'
// TMB local EasyList/EasyPrivacy domain filtering; no online classification.
#ifndef NET_URL_REQUEST_TMB_PRIVACY_FILTER_H_
#define NET_URL_REQUEST_TMB_PRIVACY_FILTER_H_
#include <algorithm>
#include <iterator>
#include <string_view>
namespace net::tmb {
HEADER
for kind in always thirdparty exceptions; do
  printf 'inline const std::string_view %s[] = {"",\n' "$kind" >> "$work/privacy"
  sed 's/^/  "/;s/$/",/' "$work/$kind.sorted" >> "$work/privacy"
  printf '};\n' >> "$work/privacy"
done
cat >> "$work/privacy" <<'HEADER'
template <size_t N>
inline bool MatchesDomain(std::string_view host, const std::string_view (&rules)[N]) {
  while (!host.empty()) {
    if (std::binary_search(std::begin(rules), std::end(rules), host)) return true;
    const auto dot = host.find('.');
    if (dot == std::string_view::npos) break;
    host.remove_prefix(dot + 1);
  }
  return false;
}
inline bool ShouldBlock(std::string_view host, bool is_third_party) {
  if (host.ends_with('.')) host.remove_suffix(1);
  if (MatchesDomain(host, exceptions)) return false;
  return MatchesDomain(host, always) ||
         (is_third_party && MatchesDomain(host, thirdparty));
}
}  // namespace net::tmb
#endif
HEADER
copy_changed "$work/privacy" "$src/net/url_request/tmb_privacy_filter.h"
include "$src/net/url_request/url_request_job_factory.cc" 'net/url_request/tmb_privacy_filter.h'
cat > "$work/network" <<'CPP'
    // TMB local network shields, applied again after redirects.
    if (request->url().SchemeIsHTTPOrHTTPS() || request->url().SchemeIsWSOrWSS()) {
      if (net::tmb::ShouldBlock(request->url().host(),
          !request->site_for_cookies().IsFirstParty(request->url()))) {
        return std::make_unique<URLRequestErrorJob>(request, ERR_BLOCKED_BY_CLIENT);
      }
    }
CPP
# Inject inside the HTTP protocol factory, before any socket or DNS request.
insert "$src/net/url_request/url_request_job_factory.cc" '  std::unique_ptr<URLRequestJob> CreateJob(URLRequest* request) const override {' 'TMB local network shields' "$work/network"
sed -i 's/request->url().host_piece()/request->url().host()/' "$src/net/url_request/url_request_job_factory.cc"

"$root/scripts/minimal_tmb_extra.sh" "$src"
node "$root/scripts/inline_app_branding.cjs" "$src" tmb "$root"
"$root/scripts/finalize_minimal_tmb.sh" "$src"

printf 'TMB minimal UI and local privacy patch applied; %s ad/tracker domain rules, %s third-party domain rules.\n' "$(wc -l < "$work/always.sorted")" "$(wc -l < "$work/thirdparty.sorted")"
# Printing is disabled in GN; keep Chromium's context-menu print gate inert.
sed -i '/^bool RenderViewContextMenu::IsPrintPreviewEnabled() const {$/,/^}/c\
bool RenderViewContextMenu::IsPrintPreviewEnabled() const {\
  // TMB has no print action.\
  return false;\
}' "$src/chrome/browser/renderer_context_menu/render_view_context_menu.cc"
# Remove Inspect Element from the native page context menu. Developer-tools
# keyboard commands stay unchanged.
inspect_menu="$src/chrome/browser/renderer_context_menu/render_view_context_menu.cc"
if ! grep -qF 'TMB removes Inspect Element from the page context menu.' "$inspect_menu"; then
  awk '
    /^  menu_model_\.AddItemWithStringId\(IDC_CONTENT_CONTEXT_INSPECTELEMENT,$/ {
      print "  // TMB removes Inspect Element from the page context menu.";
      skip = 1; next;
    }
    skip && /^ +IDS_CONTENT_CONTEXT_INSPECTELEMENT\);$/ { skip = 0; next; }
    { print }
  ' "$inspect_menu" > "$work/inspect-menu.cc"
  cmp -s "$inspect_menu" "$work/inspect-menu.cc" && { printf "Could not find Inspect Element menu item in %s\n" "$inspect_menu" >&2; exit 1; }
  cp "$work/inspect-menu.cc" "$inspect_menu"
fi
# Chromium's about:flags table contains a print-only feature that disappears
# with ENABLE_PRINTING=0; omit that stale row while keeping tmb://flags.
sed -i '/    {"align-pdf-default-print-settings-with-html",/,/printing::features::kAlignPdfDefaultPrintSettingsWithHTML)}/d' "$src/chrome/browser/about_flags.cc"
