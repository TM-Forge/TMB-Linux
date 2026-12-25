#!/usr/bin/env bash
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB MINIMAL TMB EXTRA' "$0" "$@"
fi
src="${1:?usage: minimal_tmb_extra.sh chromium-src}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
before() {
  local file="$1" anchor="$2" marker="$3" body="$4"
  grep -Fq "$marker" "$file" && return 0
  awk -v anchor="$anchor" -v body="$body" '!done&&index($0,anchor){while((getline line<body)>0)print line;close(body);done=1} {print} END{if(!done)exit 3}' "$file" > "$work/edit"
  cp "$work/edit" "$file"
}
cat > "$work/headers" <<'CPP'
  // TMB privacy signals are added before the network request starts.
  if (url().SchemeIsHTTPOrHTTPS() || url().SchemeIsWSOrWSS()) {
    extra_request_headers_.SetHeader("DNT", "1");
    extra_request_headers_.SetHeader("Sec-GPC", "1");
  }
CPP
# Insert immediately after the function opening, via an anchored replacement.
if ! grep -Fq 'TMB privacy signals' "$src/net/url_request/url_request.cc"; then
  awk -v body="$work/headers" '{print} $0=="void URLRequest::Start() {"{while((getline line<body)>0)print line;close(body);done=1} END{if(!done)exit 3}' "$src/net/url_request/url_request.cc" > "$work/edit"
  cp "$work/edit" "$src/net/url_request/url_request.cc"
fi
cat > "$work/insecure" <<'CPP'
    // TMB disables the insecure resolver independently of user preferences.
    insecure_dns_mode = net::InsecureDnsMode::kDisabled;
CPP
before "$src/chrome/browser/net/stub_resolver_config_reader.cc" '    content::GetNetworkService()->ConfigureStubHostResolver(' 'TMB disables the insecure resolver' "$work/insecure"
# Explicitly configured and pill-shaped Views backgrounds are square too.
sed -i 's/: radii_(radii), insets_(insets) {/: radii_(gfx::RoundedCornersF()), insets_(insets) {/' "$src/ui/views/background.cc"
# Tab context menu IDs live in their own namespace, separate from Chrome IDs.
cat > "$work/tabmenu" <<'CPP'
  // TMB tab menus omit pin/unpin, groups, reading lists and AI sharing.
  switch (GetCommandIdAt(index)) {
    case TabStripModel::CommandTogglePinned:
    case tabs::CommandToggleGrouped:
    case tabs::CommandAddToReadLater:
    case tabs::CommandAddToNewGroup:
    case tabs::CommandAddToExistingGroup:
    case tabs::CommandAddToNewGroupFromMenuItem:
    case tabs::CommandRemoveFromGroup:
    case tabs::CommandToggleFocusGroup:
    case tabs::CommandGlicShare:
    case tabs::CommandGlicCreateNewChat:
    case tabs::CommandGlicSwitchToRecentConversation:
    case tabs::CommandGlicUnshare:
      return false;
    default: break;
  }
CPP
if ! grep -Fq 'TMB tab menus omit' "$src/chrome/browser/ui/tabs/tab_menu_model.cc"; then
  awk -v body="$work/tabmenu" '{print} $0=="bool TabMenuModel::IsVisibleAt(size_t index) const {"{while((getline line<body)>0)print line;close(body);done=1} END{if(!done)exit 3}' "$src/chrome/browser/ui/tabs/tab_menu_model.cc" > "$work/edit"
  cp "$work/edit" "$src/chrome/browser/ui/tabs/tab_menu_model.cc"
fi
"$SCRIPT_DIR/dark_content_scheme_tmb.sh" "$src"
"$SCRIPT_DIR/disable_split_view_tmb.sh" "$src"
"$SCRIPT_DIR/disable_vertical_tabs_tmb.sh" "$src"
"$SCRIPT_DIR/remove_read_aloud_tmb.sh" "$src"
"$SCRIPT_DIR/back_to_opener_tmb.sh" "$src"
tab_menu="$src/chrome/browser/ui/tabs/tab_menu_model.cc"
sed -i 's/TMB tab menus omit groups, reading lists and AI sharing./TMB tab menus omit pin\/unpin, groups, reading lists and AI sharing./' "$tab_menu"
if ! grep -Fq 'case TabStripModel::CommandTogglePinned:' "$tab_menu"; then
  sed -i '/case tabs::CommandGlicUnshare:/a\    case TabStripModel::CommandTogglePinned:' "$tab_menu"
fi
# The third-party NTP is replaced with a static local blank page. Chromium
# disables its WebUI controller in off-the-record profiles by default, which
# turns the valid internal URL into ERR_INVALID_URL in incognito windows.
"$SCRIPT_DIR/incognito_newtab_tmb.sh" "$src"
# Omit print-preview test targets when the printing subsystem is not built.
sed -i '\|"//chrome/browser/ui/webui/print_preview:|d' "$src/chrome/test/BUILD.gn"
# Persisted pins must not bring removed actions back into the toolbar.
pins="$src/chrome/browser/ui/toolbar/pinned_toolbar/pinned_toolbar_actions_model.cc"
if ! grep -Fq '#include "chrome/browser/ui/tmb_removed_actions.h"' "$pins"; then
  sed -i '/#include "chrome\/browser\/ui\/toolbar\/pinned_toolbar\/pinned_toolbar_actions_model.h"/a\#include "chrome/browser/ui/tmb_removed_actions.h"' "$pins"
fi
cat > "$work/pins" <<'CPP'
      // TMB ignores saved pins for removed features.
      if (TmbRemovedAction(id.value())) continue;
CPP
before "$pins" '      pinned_action_ids_.push_back(id.value());' 'TMB ignores saved pins' "$work/pins"
# This interface is shared by native and WebUI profile-avatar buttons.
avatar="$src/chrome/browser/ui/views/toolbar/avatar_toolbar_button_interface.cc"
if ! grep -Fq 'TMB single-profile toolbar' "$avatar"; then
  sed -i '/bool AvatarToolbarButtonInterface::CanShowForProfile(Profile\* profile) {/,/^}/c\bool AvatarToolbarButtonInterface::CanShowForProfile(Profile*) {\n  // TMB single-profile toolbar has no avatar button.\n  return false;\n}' "$avatar"
fi
# PDF viewing uses page-layout math; retain these small geometry helpers without
# building the printer subsystem, its backend, preview, or CUPS integration.
pdf_gn="$src/pdf/BUILD.gn"
sed -i 's|"//printing",|":tmb_pdf_layout",|' "$pdf_gn"
if ! grep -Fq 'source_set("tmb_pdf_layout")' "$pdf_gn"; then
  cat >> "$pdf_gn" <<'GN'

# TMB PDF layout geometry; no printer backend or print UI.
source_set("tmb_pdf_layout") {
  sources = [
    "//printing/units.cc",
    "//printing/units.h",
    "//printing/page_setup.cc",
    "//printing/page_setup.h",
    "//printing/nup_parameters.cc",
    "//printing/nup_parameters.h",
  ]
  deps = [ "//base", "//ui/gfx", "//ui/gfx/geometry" ]
}
GN
fi
sed -i 's/"overscroll.history_navigation_enabled"/"settings.a11y.overscroll_history_navigation"/' "$src/chrome/browser/prefs/chrome_command_line_pref_store.cc"
# Square highlight shapes as well as the backgrounds, including hover/focus.
sed -i 's/return gfx::RRectF(bounds, corner_radius);/return gfx::RRectF(bounds, 0);/g; s/return gfx::RRectF(rect, rounded_corners_);/return gfx::RRectF(rect, 0);/' "$src/ui/views/controls/highlight_path_generator.cc"
# GN resolves test dependencies while generating the browser graph. Remove
# standalone print-only test/dependency entries from the minimal build graph.
find "$src/chrome" -name BUILD.gn -type f -print0 | while IFS= read -r -d '' file; do
  awk '$0 ~ /^[[:space:]]*"\/\/(chrome\/browser\/ui\/webui\/print_preview|chrome\/browser\/printing|printing)(:[^"]*)?",[[:space:]]*$/ {next} {print}' "$file" > "$work/gn"
  if ! cmp -s "$work/gn" "$file"; then cp "$work/gn" "$file"; fi
 done
# Preserve the fields used by highlight generators while pinning them to zero.
sed -i 's/rounded_corners_(corner_radius)/rounded_corners_(0)/; s/rounded_corners_(rounded_corners)/rounded_corners_(0)/; s/const float corner_radius =/[[maybe_unused]] const float corner_radius =/' "$src/ui/views/controls/highlight_path_generator.cc"
sed -i '/RoundRectHighlightPathGenerator::GetRoundRect(/,/^}/s/return gfx::RRectF(rect, 0);/return gfx::RRectF(rect, rounded_corners_);/' "$src/ui/views/controls/highlight_path_generator.cc"
# The current upstream delegate has one unconditional printing dependency.
# Remove that include and implementation, leaving the inherited hook inert.
delegate="$src/chrome/browser/ui/browser_web_contents_delegate/browser_web_contents_delegate.cc"
sed -i '\|#include "components/printing/browser/print_composite_client.h"|d' "$delegate"
sed -i '\|"//components/printing/browser",|d' "$src/chrome/browser/ui/browser_web_contents_delegate/BUILD.gn"
if ! grep -Fq 'TMB has no cross-process printing' "$delegate"; then
  awk '
    /^void BrowserWebContentsDelegate::PrintCrossProcessSubframe\(/ {
      print "void BrowserWebContentsDelegate::PrintCrossProcessSubframe(";
      print "    content::WebContents*, const gfx::Rect&, int,";
      print "    content::RenderFrameHost*) const {";
      print "  // TMB has no cross-process printing.";
      print "}";skip=1;next
    }
    skip {if($0~/^}/)skip=0;next} {print}
  ' "$delegate" > "$work/edit"
  cp "$work/edit" "$delegate"
fi
# Gate the upstream enterprise print-only unit-test source and dependency.
data_gn="$src/chrome/browser/enterprise/data_protection/BUILD.gn"
if ! grep -Fq 'import("//printing/buildflags/buildflags.gni")' "$data_gn"; then
  sed -i '/import("\/\/extensions\/buildflags\/buildflags.gni")/a\import("//printing/buildflags/buildflags.gni")' "$data_gn"
fi
sed -i 's/if (enable_extensions && enterprise_local_content_analysis) {/if (enable_extensions \&\& enterprise_local_content_analysis \&\& enable_printing) {/' "$data_gn"
# Normalize maybe_unused annotations after repeated setup runs.
sed -E -i 's/(\[\[maybe_unused\]\][[:space:]]+){2,}/[[maybe_unused]] /g' "$src/ui/views/controls/highlight_path_generator.cc" "$src/chrome/browser/ui/views/toolbar/toolbar_view.cc"
# Safe Browsing remote checks and Enhanced Protection are unavailable in TMB,
# including when an existing profile or managed preference asks for them.
sb="$src/components/safe_browsing/core/common/safe_browsing_prefs.cc"
if ! grep -Fq 'TMB uses local filtering instead of Safe Browsing uploads' "$sb"; then
  sed -i '/^bool IsSafeBrowsingEnabled(const PrefService& prefs) {$/,/^}/c\bool IsSafeBrowsingEnabled(const PrefService&) {\n  // TMB uses local filtering instead of Safe Browsing uploads.\n  return false;\n}' "$sb"
  sed -i '/^bool IsEnhancedProtectionEnabled(const PrefService& prefs) {$/,/^}/c\bool IsEnhancedProtectionEnabled(const PrefService&) {\n  // TMB Enhanced Protection is unavailable.\n  return false;\n}' "$sb"
fi
# Make generated headers part of the existing header-only GN targets.
actions_gn="$src/chrome/browser/ui/actions/BUILD.gn"
sed -i 's/sources = \[ "chrome_action_id.h" \]/sources = [ "chrome_action_id.h", "..\/tmb_removed_actions.h" ]/' "$actions_gn"
menus_gn="$src/ui/menus/BUILD.gn"
if ! grep -Fq '"tmb_commands.h"' "$menus_gn"; then
  sed -i '/"simple_menu_model.h",/a\    "tmb_commands.h",' "$menus_gn"
fi
# Filter the redesigned action-based app menu as well as SimpleMenuModel.
app_menu="$src/chrome/browser/ui/views/app_menu/action_app_menu.cc"
if ! grep -Fq '#include "chrome/browser/ui/tmb_removed_actions.h"' "$app_menu"; then
  sed -i '/#include "chrome\/browser\/ui\/views\/app_menu\/action_app_menu.h"/a\#include "chrome/browser/ui/tmb_removed_actions.h"' "$app_menu"
fi
if ! grep -Fq 'TMB action-menu feature exclusions' "$app_menu"; then
  awk '
    {print}
    /actions::ActionItem\* const child_ptr = child_base->GetActionItem\(\);/ {
      print "    // TMB action-menu feature exclusions.";
      print "    const auto tmb_action_id = child_ptr->GetActionId();";
      print "    if (tmb_action_id && TmbRemovedAction(*tmb_action_id)) continue;";
    }
  ' "$app_menu" > "$work/edit"
  cp "$work/edit" "$app_menu"
fi
# Both native product vector icons use the same TMB mark as the SVGs.
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
for file in "$src/chrome/app/vector_icons/chrome_product.icon" "$src/ui/message_center/vector_icons/chrome_product.icon"; do
  if ! cmp -s "$root/assets/tmb/icons/tmb-product.icon" "$file"; then cp "$root/assets/tmb/icons/tmb-product.icon" "$file"; fi
 done
# Explicit rounded native borders are square; preserve stroke inset geometry.
sed -i 's/corner_radius_(corner_radius)/corner_radius_(0)/' "$src/ui/views/border.cc"
if ! grep -Fq 'std::max(0.0f, corner_radius_ - half_thickness)' "$src/ui/views/border.cc"; then
  sed -i 's/corner_radius_ - half_thickness/std::max(0.0f, corner_radius_ - half_thickness)/' "$src/ui/views/border.cc"
fi
# Menus and hover fills use square edges and meet their separators cleanly.
app_menu="$src/chrome/browser/ui/views/toolbar/app_menu.cc"
sed -i 's/constexpr int kBackgroundCornerRadius = 12;/constexpr int kBackgroundCornerRadius = 0;/; s/constexpr int kBackgroundCornerRadius = 2;/constexpr int kBackgroundCornerRadius = 0;/; s/background_color_id, kBackgroundCornerRadius));/background_color_id, kBackgroundCornerRadius, kBackgroundCornerRadius, 0));/' "$app_menu"
sed -i '/case DISTANCE_ACTION_APP_MENU_CONTAINER_CORNER_RADIUS:/,+1s/return 8;/return 0;/' "$src/chrome/browser/ui/views/chrome_layout_provider.cc"
# The stock Settings BUILD.gn and its full resource graph stay intact.
# The built-in PDF viewer must not advertise a print control when the printer
# subsystem and print-preview UI are absent.
pdf_util="$src/chrome/browser/pdf/pdf_extension_util.cc"
if ! grep -Fq 'TMB PDF viewer has no print action' "$pdf_util"; then
  sed -i '/^bool IsPrintingEnabled(content::BrowserContext\* context) {$/,/^}/c\bool IsPrintingEnabled(content::BrowserContext*) {\n  // TMB PDF viewer has no print action.\n  return false;\n}' "$pdf_util"
fi
# History entries never expose a bookmark star or remove-bookmark button.
history="$src/chrome/browser/ui/webui/history/browsing_history_handler.cc"
if ! grep -Fq 'TMB history has no bookmark action' "$history"; then
  sed -i 's/BookmarkModel\* bookmark_model,/[[maybe_unused]] BookmarkModel* bookmark_model,/' "$history"
  sed -i 's/result_mojom->starred = bookmark_model->IsBookmarked(entry.url);/result_mojom->starred = false;  \/\/ TMB history has no bookmark action./' "$history"
fi

# Native app menus keep a compact, square outer edge with no top/bottom gutter.
menu_config="$src/ui/views/controls/menu/menu_config.h"
sed -i 's@int nonrounded_menu_vertical_border_size = 4;@int nonrounded_menu_vertical_border_size = 0;@; s@std::optional<int> rounded_menu_vertical_border_size;@std::optional<int> rounded_menu_vertical_border_size = 0;@' "$menu_config"
sed -i \
  '/  int corner_radius = LayoutProvider::Get()->GetCornerRadiusMetric(/,/      ShapeContextTokens::kMenuRadius);/c\  int corner_radius = 0;' \
  "$menu_config"
sed -i \
  '/  int auxiliary_corner_radius = LayoutProvider::Get()->GetCornerRadiusMetric(/,/      ShapeContextTokens::kMenuAuxRadius);/c\  int auxiliary_corner_radius = 0;' \
  "$menu_config"
sed -i \
  '/  int touchable_corner_radius = LayoutProvider::Get()->GetCornerRadiusMetric(/,/      ShapeContextTokens::kMenuTouchRadius);/c\  int touchable_corner_radius = 0;' \
  "$menu_config"

# The More tools submenu contains only Developer tools, with its native shortcut.
app_menu="$src/chrome/browser/ui/views/app_menu/action_app_menu.cc"
if ! grep -Fq 'TMB leaves only Developer tools in More tools.' "$app_menu"; then
  awk '
    { print }
    /const auto tmb_action_id = child_ptr->GetActionId\(\);/ {
      print "    const bool tmb_is_developer_submenu =";
      print "        base_action_item->GetActionItem() &&";
      print "        base_action_item->GetActionItem()->GetActionId() ==";
      print "            kActionDeveloperSubmenu;";
    }
    /if \(tmb_action_id && TmbRemovedAction\(\*tmb_action_id\)\) continue;/ {
      print "    // TMB leaves only Developer tools in More tools.";
      print "    if (tmb_is_developer_submenu &&";
      print "        (!tmb_action_id || *tmb_action_id != kActionDevTools)) continue;";
    }
  ' "$app_menu" > "$work/edit"
  cp "$work/edit" "$app_menu"
fi

# The default-browser infobar uses TMB's vector mark in both themes.
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmb_icon="$root/assets/tmb/icons/tmb-product.icon"
omnibox_icon="$src/components/omnibox/browser/vector_icons/chrome_product.icon"
if ! cmp -s "$tmb_icon" "$omnibox_icon"; then cp "$tmb_icon" "$omnibox_icon"; fi
delegate="$src/chrome/browser/ui/startup/default_browser_prompt/default_browser_infobar_delegate.cc"
if ! grep -Fq 'TMB default-browser infobar uses its product mark' "$delegate"; then
  awk '
    index($0, "DefaultBrowserInfoBarDelegate::GetVectorIcon() const {") {
      print "const gfx::VectorIcon& DefaultBrowserInfoBarDelegate::GetVectorIcon() const {";
      print "  // TMB default-browser infobar uses its product mark.";
      print "  return omnibox::kChromeProductIcon;";
      print "}";
      skip=1;
      next;
    }
    skip { if ($0 == "}") skip=0; next }
    { print }
  ' "$delegate" > "$work/edit"
  cp "$work/edit" "$delegate"
fi
registry="$src/chrome/browser/ui/infobars/browser_infobar_registry.cc"
if ! grep -Fq 'TMB default-browser infobar uses its product mark' "$registry"; then
  awk '
    /InfoBarDelegate::DEFAULT_BROWSER_INFOBAR_DELEGATE/ { infobar=1 }
    infobar && /\.SetIcon\(vector_icons::kProductRefreshIcon\)/ {
      print "            // TMB default-browser infobar uses its product mark.";
      sub(/vector_icons::kProductRefreshIcon/, "omnibox::kChromeProductIcon");
    }
    infobar && /\.SetDarkModeIcon\(features::IsRoundedIconsEnabled\(\)/ {
      print "            .SetDarkModeIcon(omnibox::kChromeProductIcon)";
      skip=1;
      next;
    }
    skip {
      if (/\.SetScope\(InfoBarScope::kGlobal\)/) { infobar=0; skip=0; print }
      next;
    }
    infobar && /\.SetScope\(InfoBarScope::kGlobal\)/ { infobar=0 }
    { print }
  ' "$registry" > "$work/edit"
  cp "$work/edit" "$registry"
fi


# Externalize the one shared relative cr.js import that would duplicate window.cr in Settings.
rollup_plugin="$src/ui/webui/resources/tools/rollup_plugin.mjs"
if ! grep -Fq 'TMB externalizes the shared cr.js module only for Settings.' "$rollup_plugin"; then
  awk '
    index($0, "      if (hostUrl === \"tmb://settings/\" && source.startsWith(\"//resources/js/\")) {") {
      print "      // TMB externalizes the shared cr.js module only for Settings.";
      print "      if (hostUrl === \"tmb://settings/\" && source === \"./cr.js\" && origin && origin.includes(\"plural_string_proxy.js\")) {";
      print "        return {id: \"tmb://resources/js/cr.js\", external: \"absolute\"};";
      print "      }";
    }
    { print }
  ' "$rollup_plugin" > "$work/edit"
  cp "$work/edit" "$rollup_plugin"
fi


# Settings-private can expose a command-line-enforced pref with no policy source label.
# Preserve its current value and enforced state without tripping NOTREACHED().
safe_pref="$src/chrome/browser/safe_browsing/settings/generated_safe_browsing_pref.cc"
if ! grep -Fq 'TMB preserves the pref state for unrecognized control sources.' "$safe_pref"; then
  awk '
    /GeneratedPref::ApplyControlledByFromPref\(/ {
      if (getline arg > 0) {
        if (arg ~ /enabled_pref/) {
          print "    apply_controlled_by_if_known(enabled_pref);";
        } else if (arg ~ /reporting_pref/) {
          print "    apply_controlled_by_if_known(reporting_pref);";
        } else {
          print;
          print arg;
        }
      }
      next;
    }
    { print }
    index($0, "GeneratedSafeBrowsingPref::ApplySafeBrowsingManagementState") { in_management=1 }
    in_management && /const bool reporting_enforced = !reporting_pref->IsUserModifiable\(\);/ {
      print "  // TMB preserves the pref state for unrecognized control sources.";
      print "  auto apply_controlled_by_if_known = [&pref_object](";
      print "      const PrefService::Preference* pref) {";
      print "    if (pref->IsManaged() || pref->IsExtensionControlled() ||";
      print "        pref->IsManagedByCustodian()) {";
      print "      extensions::settings_private::GeneratedPref::ApplyControlledByFromPref(";
      print "          &pref_object, pref);";
      print "    }";
      print "  };";
    }
  ' "$safe_pref" > "$work/edit"
  cp "$work/edit" "$safe_pref"
fi


# Some TMB-enforced preferences are not controlled by a policy source. Keep
# their enforced value while leaving controlled_by unset instead of crashing.
generated_pref="$src/chrome/browser/extensions/api/settings_private/generated_pref.cc"
if ! grep -Fq 'TMB leaves unsupported control-source labels unset.' "$generated_pref"; then
  awk '
    index($0, "void GeneratedPref::ApplyControlledByFromPref(") { in_pref=1 }
    in_pref && /^  NOTREACHED\(\);$/ {
      print "  // TMB leaves unsupported control-source labels unset.";
      print "  // The caller preserves the enforced value and enforcement state.";
      in_pref=0;
      next;
    }
    index($0, "void GeneratedPref::ApplyControlledByFromContentSettingSource(") { in_pref=0 }
    { print }
  ' "$generated_pref" > "$work/edit"
  cp "$work/edit" "$generated_pref"
fi


# Keep Settings routes valid when TMB hides Chromium-only categories.
settings_route="$src/chrome/browser/resources/settings/route.ts"
if ! grep -Fq 'TMB falls back to a visible Settings section.' "$settings_route"; then
  awk '
    index($0, "return routes.PEOPLE;") {
      print "    // TMB falls back to a visible Settings section.";
      print "    return routes.PEOPLE || routes.PRIVACY || routes.APPEARANCE ||";
      print "        routes.ABOUT || routes.BASIC;";
      next;
    }
    { print }
  ' "$settings_route" > "$work/edit"
  cp "$work/edit" "$settings_route"
fi

settings_main="$src/chrome/browser/resources/settings/settings_main/settings_main.ts"
if ! grep -Fq 'route: Route|undefined' "$settings_main"; then
  sed -i \
    's/private renderPlugin_(route: Route): boolean/private renderPlugin_(route: Route|undefined): boolean/; s/return this.inSearchMode_ ||/return !!route \&\& (this.inSearchMode_ ||/; s/route.contains(this.lastRoute_));/route.contains(this.lastRoute_)));/' \
    "$settings_main"
fi

if ! grep -Fq 'TMB keeps the guest route valid.' "$settings_route"; then
  awk '
    /let guestTopLevelRoute = routes.SEARCH;/ {
      print "  // TMB keeps the guest route valid when Search is hidden.";
      print "  let guestTopLevelRoute = routes.SEARCH || routes.PRIVACY ||";
      print "      routes.APPEARANCE || routes.DOWNLOADS || routes.ABOUT || routes.BASIC;";
      next;
    }
    /guestTopLevelRoute = routes.PRIVACY;/ {
      print "  guestTopLevelRoute = routes.PRIVACY || guestTopLevelRoute;";
      next;
    }
    { print }
  ' "$settings_route" > "$work/edit"
  cp "$work/edit" "$settings_route"
fi


# Ignore every browser-process CLI argument; retain only Chromium's internal
# --type child-process invocation and TMB's fixed runtime switches.
chrome_main="$src/chrome/app/chrome_main.cc"
if ! grep -Fq 'TMB ignores browser-process command-line arguments.' "$chrome_main"; then
  if ! grep -Fq '#include <string_view>' "$chrome_main"; then
    sed -i '/#include <optional>/a #include <string_view>' "$chrome_main"
  fi
  awk '
    index($0, "int ChromeMain(int argc, const char** argv) {") {
      print;
      print "#if BUILDFLAG(IS_LINUX)";
      print "  // TMB ignores browser-process command-line arguments.";
      print "  const char* tmb_browser_argv[4];";
      print "  bool tmb_is_subprocess = false;";
      print "  for (int i = 1; i < argc; ++i) {";
      print "    // SAFETY: argc and argv are provided by the process entrypoint."; print "    const std::string_view arg(UNSAFE_BUFFERS(argv[i]));";
      print "    if (arg == \"--type\" || arg.starts_with(\"--type=\")) {";
      print "      tmb_is_subprocess = true;";
      print "      break;";
      print "    }";
      print "  }";
      print "  if (!tmb_is_subprocess) {";
      print "    tmb_browser_argv[0] = argv[0];";
      print "    tmb_browser_argv[1] = \"--disable-features=InitialWebUI,WebUIToolbarProcessOverheadExperiment\";";
      print "    tmb_browser_argv[2] = \"--disable-component-update\";";
      print "    tmb_browser_argv[3] = \"--disable-extensions\";";
      print "    argc = 4;";
      print "    argv = tmb_browser_argv;";
      print "  }";
      print "#endif  // BUILDFLAG(IS_LINUX)";
      next;
    }
    { print }
  ' "$chrome_main" > "$work/edit"
  cp "$work/edit" "$chrome_main"
fi

linux_paths="$src/chrome/common/chrome_paths_linux.cc"
if ! grep -Fq 'TMB uses its own profile directory.' "$linux_paths"; then
  awk '
    /std::string data_dir_basename = "chromium";/ {
      print "  // TMB uses its own profile directory.";
      print "  std::string data_dir_basename = \"time-mini-browser\";";
      next;
    }
    { print }
  ' "$linux_paths" > "$work/edit"
  cp "$work/edit" "$linux_paths"
fi

if ! grep -Fq '#include "base/compiler_specific.h"' "$chrome_main"; then
  sed -i '/#include "base\/command_line.h"/a #include "base/compiler_specific.h"' "$chrome_main"
fi

# TMB does not show omnibox promotional hints such as the @history prompt.
featured_search="$src/components/omnibox/browser/featured_search_provider.cc"
sed -i \
  's/bool show_iph_matches)/bool \/\*show_iph_matches\*\/)/; s/show_iph_matches_(show_iph_matches)/show_iph_matches_(false)/' \
  "$featured_search"

# Restore the remaining Settings sections while keeping the removed sections
# hidden. Undefined visibility values also hide menu links in Chromium's UI.
page_visibility="$src/chrome/browser/resources/settings/page_visibility.ts"
if ! grep -Fq 'TMB keeps the remaining Settings sections visible.' "$page_visibility"; then
  awk '
    /return \{a11y: false, ai: false, autofill: false,/ {
      print "    // TMB keeps the remaining Settings sections visible.";
      print "    return {";
      print "      a11y: false,";
      print "      ai: false,";
      print "      appearance: true,";
      print "      autofill: false,";
      print "      defaultBrowser: true,";
      print "      downloads: true,";
      print "      extensions: false,";
      print "      languages: true,";
      print "      onStartup: true,";
      print "      people: false,";
      print "      performance: true,";
      print "      privacy: true,";
      print "      reset: true,";
      print "      safetyHub: true,";
      print "      search: false,";
      print "      system: true,";
      print "      yourSavedInfo: false,";
      print "    };";
      next;
    }
    { print }
  ' "$page_visibility" > "$work/edit"
  cp "$work/edit" "$page_visibility"
fi

# Product logos are inlined by inline_app_branding.cjs after these patches.

# Build More tools with only the Developer tools command and its shortcut.
app_menu_manager="$src/chrome/browser/ui/views/app_menu/action_app_menu_manager.cc"
if ! grep -Fq 'TMB More tools contains only Developer tools.' "$app_menu_manager"; then
  awk '
    !skip && index($0, "section.AddSubmenu(kActionDeveloperSubmenu, [this](") {
      print "        // TMB More tools contains only Developer tools.";
      print "        section.AddSubmenu(kActionDeveloperSubmenu, [](AppMenuBuilder& sub) {";
      print "          sub.AddAction(kActionDevTools);";
      print "        });";
      skip = 1;
      next;
    }
    skip && $0 == "        });" { skip = 0; next }
    skip { next }
    { print }
  ' "$app_menu_manager" > "$work/edit"
  cp "$work/edit" "$app_menu_manager"
fi

# Caption button hover fills use square bounds instead of circular ink drops.
caption_button="$src/ui/views/window/frame_caption_button.cc"
if ! grep -Fq 'TMB caption-button highlights are square.' "$caption_button"; then
  awk '
    /std::optional<gfx::RRectF> GetRoundRect\(const gfx::RectF& rect\) override \{/ {
      print;
      print "    // TMB caption-button highlights are square.";
      print "    return gfx::RRectF(rect, 0);";
      in_round_rect = 1;
      next;
    }
    in_round_rect && $0 == "  }" { print; in_round_rect = 0; next }
    in_round_rect { next }
    /void FrameCaptionButton::DrawHighlight\(gfx::Canvas\* canvas,/ {
      print "void FrameCaptionButton::DrawHighlight(gfx::Canvas* canvas,";
      print "                                       cc::PaintFlags flags) {";
      print "  canvas->DrawRect(GetLocalBounds(), flags);";
      print "}";
      in_highlight = 1;
      next;
    }
    in_highlight && $0 == "}" { in_highlight = 0; next }
    in_highlight { next }
    { print }
  ' "$caption_button" > "$work/edit"
  cp "$work/edit" "$caption_button"
fi

# Tabs are full-height rectangular targets with no top strip inset.
layout_constants="$src/chrome/browser/ui/layout_constants.cc"
if ! grep -Fq 'TMB removes the top tab-strip margin.' "$layout_constants"; then
  sed -i \
    '/case LayoutConstant::kTabStripPadding:/a\      // TMB removes the top tab-strip margin.' \
    "$layout_constants"
  sed -i \
    '/case LayoutConstant::kTabStripPadding:/,/case LayoutConstant::kTabSeparatorHeight:/s/return 6;/return 0;/' \
    "$layout_constants"
fi

horizontal_tab_style="$src/chrome/browser/ui/views/tabs/common/horizontal_tab_style_views.cc"
if ! grep -Fq 'TMB tab hover fills the full square tab bounds.' "$horizontal_tab_style"; then
  awk '
    /float content_corner_radius =/ {
      print "  // TMB tab hover fills the full square tab bounds.";
      print "  float content_corner_radius = 0;";
      skip_content_radius = 1;
      next;
    }
    skip_content_radius { skip_content_radius = 0; next }
    /float extension_corner_radius = tab_style\(\)->GetBottomCornerRadius\(\)/ {
      print "  float extension_corner_radius = 0;";
      next;
    }
    /float tab_height = GetLayoutConstant\(LayoutConstant::kTabHeight\) \* scale;/ {
      print "    float tab_height = aligned_bounds.height();";
      next;
    }
    /if \(path_type != TabStyle::PathType::kHitTest\) \{/ {
      skip_height_adjustment = 1;
      next;
    }
    skip_height_adjustment && /^    \}$/ { skip_height_adjustment = 0; next }
    skip_height_adjustment { next }
    /float top = aligned_bounds.y\(\) \+/ {
      print "    float top = aligned_bounds.y();";
      skip_top_padding = 1;
      next;
    }
    skip_top_padding {
      skip_top_padding = 0;
      next;
    }
    { print }
  ' "$horizontal_tab_style" > "$work/edit"
  cp "$work/edit" "$horizontal_tab_style"
fi
sed -E -i \
  -e 's@float tab_top = aligned_bounds.y\(\) \+@float tab_top = aligned_bounds.y();@' \
  -e '/^[[:space:]]*GetLayoutConstant\(LayoutConstant::kTabStripPadding\) \* scale;$/d' \
  -e '/^[[:space:]]*tab_height -= GetLayoutConstant\(LayoutConstant::kTabStripPadding\) \* scale;$/d' \
  -e '/^[[:space:]]*tab_height -=$/,+1d' \
  "$horizontal_tab_style"
