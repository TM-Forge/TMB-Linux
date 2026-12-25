#!/usr/bin/env bash
# Apply TMB-only UI removals and product-logo routing with Linux commands.
set -euo pipefail

# Preserve standalone/copied helper use when the UI library is unavailable.
if [[ -f "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh" ]]; then
    source "$(dirname -- "${BASH_SOURCE[0]}")/tma_ui.sh"
    tma_ui_optional 'TMB PRUNE UI' "$0" "$@"
fi
src="${1:?usage: prune_ui_tmb.sh chromium-src}"

need() {
  [[ -f "$1" ]] || { printf 'error: missing source file: %s\n' "$1" >&2; exit 1; }
}

replace_chrome_product_symbol() {
  local file="$1" tmp="${1}.tmb-edit"
  if ! awk '
    {
      if (!inside && index($0, "<g id=\"chrome-product\"") > 0) {
        open_at = index($0, "<g id=\"chrome-product\"")
        tail = substr($0, open_at)
        open_end = index(tail, ">")
        open_tag = substr(tail, 1, open_end)
        viewbox = ""
        if (index(open_tag, "viewBox=\"0 0 16 16\"") > 0) {
          viewbox = " viewBox=\"0 0 16 16\""
          transform = "scale(0.0426666667)"
        } else if (index(open_tag, "viewBox=\"0 -960 960 960\"") > 0) {
          viewbox = " viewBox=\"0 -960 960 960\""
          transform = "translate(0 -960) scale(2.56)"
        } else {
          transform = "scale(0.0533333333)"
        }
        prefix = substr($0, 1, open_at - 1)
        close_at = index(tail, "</g>")
        print prefix "      <g id=\"chrome-product\"" viewbox ">"
        print "        <path transform=\"" transform "\" d=\"M43 43h289v45H209v244h-42V88H43z\"></path>"
        print "        <path transform=\"" transform "\" d=\"M43 131h289v45H85v36h124v45H85v35h247v45H43z\"></path>"
        if (close_at > 0) {
          after = substr(tail, close_at + 4)
          if (after != "") print after
        } else {
          inside = 1
        }
        next
      }
      if (inside) {
        close_at = index($0, "</g>")
        if (close_at > 0) {
          print substr($0, 1, close_at - 1) "</g>" substr($0, close_at + 4)
          inside = 0
        }
        next
      }
      print
    }
    END { if (inside) exit 2 }
  ' "$file" > "$tmp"; then
    rm -f "$tmp"
    printf 'error: failed replacing Chromium product symbol in %s\n' "$file" >&2
    exit 1
  fi
  if ! cmp -s "$tmp" "$file"; then cp "$tmp" "$file"; fi
  rm -f "$tmp"
}

replace_block() {
  local file="$1" key="$2" replacement="$3" tmp="${1}.tmb-edit"
  grep -Fq -- "$replacement" "$file" && return 0
  if ! awk -v key="$key" -v replacement="$replacement" '
    BEGIN { done = 0 }
    index($0, key) && !done {
      print replacement
      done = 1
      if ($0 !~ /;[[:space:]]*$/) {
        while (getline line > 0) {
          if (line ~ /;[[:space:]]*$/) break
        }
      }
      next
    }
    { print }
    END { if (!done) exit 3 }
  ' "$file" > "$tmp"; then
    rm -f "$tmp"
    printf 'error: source anchor not found: %s in %s\n' "$key" "$file" >&2
    exit 1
  fi
  mv -f "$tmp" "$file"
}

remove_brace_block() {
  local file="$1" key="$2" replacement="$3" tmp="${1}.tmb-edit"
  grep -Fq -- "$replacement" "$file" && return 0
  if ! awk -v key="$key" -v replacement="$replacement" '
    BEGIN { done = 0; skipping = 0; depth = 0; opened = 0 }
    !skipping && !done && index($0, key) {
      print replacement
      done = 1
      skipping = 1
      for (i = 1; i <= length($0); i++) {
        ch = substr($0, i, 1)
        if (ch == "{") depth++
        else if (ch == "}") depth--
      }
      if (depth > 0) opened = 1
      if (opened && depth == 0) skipping = 0
      next
    }
    skipping {
      for (i = 1; i <= length($0); i++) {
        ch = substr($0, i, 1)
        if (ch == "{") depth++
        else if (ch == "}") depth--
      }
      if (depth > 0) opened = 1
      if (opened && depth == 0) skipping = 0
      next
    }
    { print }
    END { if (!done || skipping) exit 3 }
  ' "$file" > "$tmp"; then
    rm -f "$tmp"
    printf 'error: source block not found or unbalanced in %s\n' "$file" >&2
    exit 1
  fi
  mv -f "$tmp" "$file"
}

remove_cpp_call() {
  local file="$1" key="$2" marker="$3" tmp="${1}.tmb-edit"
  grep -Fq -- "$marker" "$file" && return 0
  if ! awk -v key="$key" -v marker="$marker" '
    BEGIN { done = 0; pending = 0 }
    {
      if (pending) {
        if (index($0, key)) {
          print marker
          done++
          pending = 0
          next
        }
        print previous
        pending = 0
      }
      if (index($0, key)) {
        print marker
        done++
        next
      }
      if (index($0, "map.AddWebUIConfig(") ||
          index($0, "map.AddUntrustedWebUIConfig(")) {
        previous = $0
        pending = 1
        next
      }
      print
    }
    END {
      if (pending) print previous
      if (!done) exit 3
    }
  ' "$file" > "$tmp"; then
    rm -f "$tmp"
    printf 'error: WebUI registration not found: %s in %s\n' "$key" "$file" >&2
    exit 1
  fi
  mv -f "$tmp" "$file"
}
about_html="$src/chrome/browser/resources/settings/about_page/about_page.html.ts"
theme_source="$src/chrome/browser/ui/webui/theme_source.cc"
ntp_ui="$src/chrome/browser/ui/webui/new_tab_page/new_tab_page_ui.cc"
ntp_load_data="$src/chrome/browser/ui/webui/new_tab_page/core/ntp_load_time_data.cc"
settings_ui="$src/chrome/browser/ui/webui/settings/settings_ui.cc"
third_party_ntp="$src/chrome/browser/resources/new_tab_page_third_party/new_tab_page_third_party.html"
bookmark_bar="$src/chrome/browser/ui/bookmarks/bookmark_bar_controller.cc"
app_menu="$src/chrome/browser/ui/toolbar/app_menu_model.cc"
webui_configs="$src/chrome/browser/ui/webui/chrome_web_ui_configs.cc"
untrusted_configs="$src/chrome/browser/ui/webui/chrome_untrusted_web_ui_configs.cc"

for file in "$about_html" "$theme_source" "$ntp_ui" "$ntp_load_data" "$settings_ui" \
            "$third_party_ntp" "$bookmark_bar" "$app_menu" "$webui_configs" "$untrusted_configs"; do
  need "$file"
done

# Serve product logos through a stable path that always resolves to TMB's
# packaged IDR_PRODUCT_LOGO_32 resource, regardless of the Chromium channel.
sed -i 's/if (parsed_path == "current-channel-logo") {/if (parsed_path == "current-channel-logo" || parsed_path == "tmb-product-logo") {/' "$theme_source"
grep -q 'parsed_path == "tmb-product-logo"' "$theme_source"
sed -i "s/resource_id = webui::CurrentChannelLogoResourceId();/resource_id = IDR_PRODUCT_LOGO_32;/" "$theme_source"
sed -i 's|tmb://theme/IDR_PRODUCT_LOGO_32|tmb://theme/tmb-product-logo|g' "$about_html"
logo_files="$(grep -rlF 'current-channel-logo' "$src/chrome/browser/resources" "$src/ui/webui/resources" || true)"
if [[ -n "$logo_files" ]]; then
  while IFS= read -r file; do
    sed -i 's|chrome://theme/current-channel-logo|tmb://theme/tmb-product-logo|g; s|tmb://theme/current-channel-logo|tmb://theme/tmb-product-logo|g' "$file"
  done <<< "$logo_files"
fi

# Replace the remaining shared Chromium product symbols with the TMB mark.
for file in \
  "$src/chrome/browser/resources/settings/icons.html.ts" \
  "$src/chrome/browser/resources/webui_browser/icons.html.ts" \
  "$src/ui/webui/resources/cr_elements/icons.html.ts"; do
  need "$file"
  replace_chrome_product_symbol "$file"
done

# The TMB new-tab page never shows visited-site tiles or AI/Compose entry points.
replace_block "$ntp_load_data" '"shortcutsEnabled",' '  dict.Set("shortcutsEnabled", false);'
replace_block "$ntp_load_data" '"searchboxShowComposeEntrypoint",' '  dict.Set("searchboxShowComposeEntrypoint", false);'
if grep -Fq 'auto* service = AimEligibilityServiceFactory::GetForProfile(profile);' "$ntp_load_data"; then
  sed -i '/  auto[*] service = AimEligibilityServiceFactory::GetForProfile(profile);/{N;s/.*/  \/\/ TMB has no AI eligibility.\n  bool aim_eligible = false;/;}' "$ntp_load_data"
fi
sed -i 's/service ? service->GetLhsRailConfig() : nullptr;/nullptr;/' "$ntp_load_data"
replace_block "$ntp_load_data" '"ntpRealboxDynamicAiModeButton",' '  dict.Set("ntpRealboxDynamicAiModeButton", false);'
replace_block "$ntp_load_data" '"searchboxShowComposebox",' '  dict.Set("searchboxShowComposebox", false);'
replace_block "$ntp_load_data" '"composeboxPersistentAimButton",' '  dict.Set("composeboxPersistentAimButton", false);'
replace_block "$ntp_load_data" '"composeboxPersistentAimButtonWithX",' '  dict.Set("composeboxPersistentAimButtonWithX", false);'

# Make the AI settings route unavailable, including after Glic state updates.
replace_block "$settings_ui" 'html_source->AddBoolean("showAiPage",' '  html_source->AddBoolean("showAiPage", false);'
replace_block "$settings_ui" 'html_source->AddBoolean("showAiPageAiFeatureSection",' '  html_source->AddBoolean("showAiPageAiFeatureSection", false);'
sed -i 's/update.Set("showAiPage", true);/update.Set("showAiPage", false);/' "$settings_ui"
sed -i '/bool show_ai_features_section = show_ai_settings_for_testing;/d; /show_ai_features_section |= visible;/d; /show_ai_features_section |= show_on_device_ai_settings;/d' "$settings_ui"

# The standalone third-party NTP host intentionally serves an empty document.
cat > "$third_party_ntp" <<'HTML'
<!doctype html>
<html><head><meta charset="utf-8"><title></title></head><body></body></html>
HTML

# Hide bookmarks and extension-management UI and direct routes.
sed -i '/  BookmarkBar::State state =$/,+1c\  BookmarkBar::State state = BookmarkBar::HIDDEN;' "$bookmark_bar"
if ! grep -Fq 'TMB omits the bookmarks menu.' "$app_menu"; then
  if grep -Fq 'if (false) {' "$app_menu"; then
    remove_brace_block "$app_menu" 'if (false) {' '  // TMB omits the bookmarks menu.'
  else
    remove_brace_block "$app_menu" 'if (!browser_->GetProfile()->IsGuestSession()) {' '  // TMB omits the bookmarks menu.'
  fi
fi
remove_brace_block "$app_menu" 'bool ArePromotionsEnabled() {' '  // TMB omits the promotions helper.'
if ! grep -Fq 'TMB omits the extensions menu.' "$app_menu"; then
  python3 - "$app_menu" <<'PY'
import sys
from pathlib import Path
path = Path(sys.argv[1])
text = path.read_text()
start_marker = '  // Extensions and Skills sub menu.\n'
end_marker = '  AddItemWithStringIdAndVectorIcon(\n      this, IDC_CLEAR_BROWSING_DATA, IDS_CLEAR_BROWSING_DATA,'
start = text.find(start_marker)
end = text.find(end_marker, start)
if start < 0 or end < 0:
    raise SystemExit('error: extensions menu range not found in app_menu_model.cc')
text = text[:start] + '  // TMB omits the extensions menu.\n\n' + text[end:]
path.write_text(text)
PY
fi
remove_brace_block "$app_menu" 'if (glic::GlicEnabling::IsEnabledForProfile(browser_->GetProfile())) {' '  // TMB omits the AI entry point.'
sed -i '/map.AddWebUIConfig(std::make_unique<BookmarksSidePanelUIConfig>());/d; /map.AddWebUIConfig(std::make_unique<BookmarksUIConfig>());/d; /map.AddWebUIConfig(std::make_unique<extensions::ExtensionsUIConfig>());/d' "$webui_configs"
remove_cpp_call "$webui_configs" "ContextualTasksUIConfig" "  // TMB omits AI contextual tasks."
remove_cpp_call "$webui_configs" "glic::GlicExperimentalOptInUIConfig" "  // TMB omits Glic opt-in UI."
remove_cpp_call "$webui_configs" "glic::GlicUIConfig" "  // TMB omits Glic UI."
remove_cpp_call "$webui_configs" "private_ai::PrivateAiInternalsUIConfig" "  // TMB omits private AI internals UI."
remove_cpp_call "$untrusted_configs" "ComposeUIUntrustedConfig" "  // TMB omits Compose AI UI."
remove_cpp_call "$untrusted_configs" "glic::SelectionOverlayUntrustedUIConfig" "  // TMB omits the Glic selection overlay."
remove_cpp_call "$untrusted_configs" "ttc::AiOverlayDialogUntrustedUIConfig" "  // TMB omits the AI overlay dialog."

# Replace user-facing Chromium product references in Chrome's GRD string tables.
string_files="$(find "$src/chrome/app" -type f \( -name '*.grd' -o -name '*.grdp' \) -exec grep -l 'Chromium' {} + || true)"
if [[ -n "$string_files" ]]; then
  while IFS= read -r file; do sed -i 's/Chromium/TMB/g' "$file"; done <<< "$string_files"
fi

# Verify the key UI switches survived the edit.
grep -q 'dict.Set("shortcutsEnabled", false);' "$ntp_load_data"
grep -q 'dict.Set("searchboxShowComposeEntrypoint", false);' "$ntp_load_data"
grep -q 'html_source->AddBoolean("showAiPage", false);' "$settings_ui"
grep -q 'BookmarkBar::State state = BookmarkBar::HIDDEN;' "$bookmark_bar"
grep -q 'TMB omits the extensions menu' "$app_menu"
if grep -rqF 'current-channel-logo' "$src/chrome/browser/resources" "$src/ui/webui/resources"; then
  printf 'error: Chromium channel-logo references remain in browser resources\n' >&2
  exit 1
fi

printf 'TMB UI patch applied: TMB logos, no AI entry points, visited tiles, bookmarks, or extensions UI\n'
