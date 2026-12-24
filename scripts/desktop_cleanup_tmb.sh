#!/usr/bin/env bash
# Lock local transport security and keep New Tab offline.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB DESKTOP CLEANUP' "$0" "$@"
fi
src="$1"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
copy_changed() { if ! cmp -s "$1" "$2"; then cp "$1" "$2"; fi; }
sed_changed() {
  local file="$1"; shift
  local expression
  local -a expressions=()
  for expression in "$@"; do expressions+=(-e "$expression"); done
  sed "${expressions[@]}" "$file" > "$work/edit"
  copy_changed "$work/edit" "$file"
}
map="$src/content/public/browser/webui_config_map.cc"
sed_changed "$map" 's/host != "history" && host != "version"/host != "history"/'
client="$src/chrome/browser/autocomplete/chrome_autocomplete_provider_client.cc"
if ! grep -Fq 'TMB omits removed internal pages from completion.' "$client"; then
  sed_changed "$client" '/  for (base::cstring_view chrome_builtin_host : url_hosts) {/a\    // TMB omits removed internal pages from completion.\n    if (chrome_builtin_host == "version" || chrome_builtin_host == "chrome-urls" ||\n        chrome_builtin_host == "about") continue;'
fi
clear="$src/chrome/browser/resources/settings/clear_browsing_data_dialog/clear_browsing_data_dialog.ts"
sed_changed "$clear" '/^const ALL_BROWSING_DATATYPES_LIST:/,/^];/ { /  BrowsingDataType.FORM_DATA,/d; /  BrowsingDataType.HOSTED_APPS_DATA,/d; }'
privacy="$src/chrome/browser/resources/settings/privacy_page/privacy_page.html"
sed_changed "$privacy" '/    <cr-link-row id="siteSettingsLinkRow"/,/role-description=.*<\/cr-link-row>/d'
recent="$src/chrome/browser/ui/tabs/recent_tabs_sub_menu_model.cc"
sed_changed "$recent" '/^void RecentTabsSubMenuModel::BuildTabsFromOtherDevices() {$/,/^}/c\void RecentTabsSubMenuModel::BuildTabsFromOtherDevices() {\n  // TMB has no remote-device UI or session-sync fetch.\n}' 's/^bool SortSessionsByRecency(/[[maybe_unused]] bool SortSessionsByRecency(/' '/      session_sync_service_($/,/              browser->GetProfile())),/c\      session_sync_service_(nullptr),' '/    if (HistoryClustersSidePanelCoordinator::IsSupported(/,/    }/d' '/  \/\/ - History to open in side panel\./d'
# Sync stays disabled even with a previously synced profile.
prefs="$src/chrome/browser/prefs/chrome_command_line_pref_store.cc"
if ! grep -Fq 'SetValue("sync.managed"' "$prefs"; then
  sed_changed "$prefs" '/TMB locked strict local transport security/a\  SetValue("sync.managed", base::Value(true), WriteablePrefStore::DEFAULT_PREF_WRITE_FLAGS);'
fi
shell="$src/chrome/browser/shell_integration_linux.cc"
sed_changed "$shell" '/^std::string GetProgramClassName(const base::CommandLine& command_line,$/,/^}/c\std::string GetProgramClassName(const base::CommandLine&,\n                                const std::string&) {\n  return "TMB";\n}' '/^std::string GetProgramClassClass(const base::CommandLine& command_line,$/,/^}/c\std::string GetProgramClassClass(const base::CommandLine&,\n                                 const std::string&) {\n  return "TMB";\n}' '/^std::string GetIconName() {$/,/^}/c\std::string GetIconName() {\n  return "tmb";\n}'
sed_changed "$src/chrome/common/channel_info_posix.cc" '/^std::string GetDesktopName(base::Environment\* env) {$/,/^}/c\std::string GetDesktopName(base::Environment*) {\n  return "TMB.desktop";\n}'
# A dark switch track stays distinct on an orange hover row.
toggle="$src/ui/webui/resources/cr_elements/cr_toggle/cr_toggle.css"
if ! grep -Fq 'TMB high-contrast square switch rails.' "$toggle"; then
cat >> "$toggle" <<'CSS'

/* TMB high-contrast square switch rails. */
:host(:not([disabled])) #bar {
  background: #18191c;
  border: 1px solid #c8c8cc;
}
:host([checked]:not([disabled])) #bar { border-color: #ffb46b; }
:host(:not([disabled])) #knob { background: #f4f4f5; }
:host([checked]:not([disabled])) #knob { background: #ff7818; }
CSS
fi
printf 'TMB removed legacy data rows, remote devices, internal pages and desktop identity applied.\n'
row="$src/ui/webui/resources/cr_elements/cr_actionable_row_style_lit.css"
if ! grep -Fq 'TMB contrasting foregrounds on orange actionable rows.' "$row"; then
cat >> "$row" <<'CSS'

/* TMB contrasting foregrounds on orange actionable rows. */
:host(:not([no-hover], [effectively-disabled_]):is(:hover, :active)) {
  color: #18191c;
  --cr-primary-text-color: #18191c;
  --cr-secondary-text-color: #292a2e;
  --cr-link-color: #18191c;
  --cr-link-row-start-icon-color: #18191c;
}
CSS
fi
button="$src/ui/webui/resources/cr_elements/cr_button/cr_button.css"
if ! grep -Fq 'TMB readable text on orange button hover.' "$button"; then
cat >> "$button" <<'CSS'

/* TMB readable text on orange button hover. */
:host(:not([disabled]):hover) {
  color: #18191c;
  --cr-button-text-color: #18191c;
  --cr-hover-background-color: #ff7818;
  --cr-hover-on-prominent-background-color: #ff7818;
}
CSS
fi
# Keep shared component CSS compliant with Chromium's stylelint formatting.
awk '
  /^:host.*#(bar|knob) \{ (background|border-color):/ && previous!="" {print ""}
  {print; previous=$0}
' "$toggle" > "$work/edit"
copy_changed "$work/edit" "$toggle"
