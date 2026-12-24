'use strict';
const fs = require('node:fs');
const path = require('node:path');

const src = process.argv[2];
if (!src) throw new Error('usage: disable_web_app_install_shortcuts_tmb.cjs CHROMIUM_SRC');

function update(relativePath, transform) {
  const file = path.join(src, relativePath);
  const before = fs.readFileSync(file, 'utf8');
  const after = transform(before);
  if (after !== before) {
    fs.writeFileSync(file, after);
    process.stdout.write(`Patched ${relativePath}\n`);
  }
}

function replaceOnce(text, oldText, newText, marker, label) {
  if (text.includes(marker)) return text;
  if (!text.includes(oldText)) throw new Error(`Could not find ${label}`);
  return text.replace(oldText, newText);
}

update('chrome/browser/web_applications/web_app_utils.cc', text => replaceOnce(
  text,
  `bool AreWebAppsUserInstallable(Profile* profile) {
  return AreWebAppsEnabled(profile) && !profile->IsGuestSession() &&
         !profile->IsOffTheRecord() &&
         IsWebAppInstallByUserPolicyEnabled(profile);
}`,
  `bool AreWebAppsUserInstallable(Profile* /*profile*/) {
  // TMB does not allow installing web apps from websites.
  return false;
}`,
  'TMB does not allow installing web apps from websites',
  'AreWebAppsUserInstallable implementation'));

update('chrome/browser/ui/web_applications/web_app_ui_utils.cc', text => {
  const marker = 'TMB does not offer installed-app window actions.';
  if (text.includes(marker)) return text;
  const pattern = /std::u16string GetOpenPWALabel\(BrowserWindowInterface\* browser\) \{[\s\S]*?\n\}(?=\n\n\}  \/\/ namespace web_app)/;
  if (!pattern.test(text)) throw new Error('Could not find GetOpenPWALabel implementation');
  return text.replace(pattern, `std::u16string GetOpenPWALabel(BrowserWindowInterface* /*browser*/) {
  // TMB does not offer installed-app window actions.
  return {};
}`);
});

update('chrome/browser/ui/toolbar/app_menu_model.cc', text => {
  const marker = 'TMB does not expose web app installation or shortcuts.';
  if (text.includes(marker)) return text;
  const start = text.indexOf('  if (std::u16string install_item = web_app::GetInstallPWALabel(browser);');
  const endLine = '  SetElementIdentifierAt(GetItemCount() - 1, AppMenuModel::kCreateShortcutItem);';
  const endStart = start < 0 ? -1 : text.indexOf(endLine, start);
  if (start < 0 || endStart < 0) throw new Error('Could not find install/open/shortcut menu entries');
  const end = endStart + endLine.length;
  return text.slice(0, start) + `  // ${marker}\n` + text.slice(end);
});

update('chrome/browser/ui/browser_command_controller.cc', text => {
  let result = text;
  const marker = 'TMB disables web app install and shortcut commands.';
  if (!result.includes(marker)) {
    const start = result.indexOf('    case IDC_CREATE_SHORTCUT:\n      base::RecordAction(base::UserMetricsAction("CreateShortcut"));');
    const endText = `      web_app::CreateWebAppFromCurrentWebContents(
          browser_, web_app::WebAppInstallFlow::kInstallSite);
      break;`;
    const endStart = start < 0 ? -1 : result.indexOf(endText, start);
    if (start < 0 || endStart < 0) throw new Error('Could not find shortcut/install command dispatch');
    const end = endStart + endText.length;
    result = result.slice(0, start) + `    case IDC_CREATE_SHORTCUT:
    case IDC_INSTALL_PWA:
      // ${marker}
      break;` + result.slice(end);
  }

  const enableMarker = 'TMB keeps web app install and shortcut commands disabled.';
  if (!result.includes(enableMarker)) {
    const start = result.indexOf('  bool can_create_web_app = web_app::CanCreateWebApp(browser_);');
    const endLine = '#endif  // BUILDFLAG(IS_MAC) || BUILDFLAG(IS_LINUX) || BUILDFLAG(IS_WIN)';
    const endStart = start < 0 ? -1 : result.indexOf(endLine, start);
    if (start < 0 || endStart < 0) throw new Error('Could not find install/shortcut command enablement');
    const end = endStart + endLine.length;
    result = result.slice(0, start) + `  // ${enableMarker}
  command_updater_->UpdateCommandEnabled(IDC_INSTALL_PWA, false);
  command_updater_->UpdateCommandEnabled(IDC_CREATE_SHORTCUT, false);` + result.slice(end);
  }
  return result;
});

update('chrome/browser/ui/tmb_removed_actions.h', text => {
  const cases = ['    case kActionInstallPwa:', '    case kActionOpenInPwaWindow:'];
  const missing = cases.filter(item => !text.includes(item));
  if (!missing.length) return text;
  const anchor = '    case kActionCreateShortcut:';
  if (!text.includes(anchor)) throw new Error('Could not find generated TMB action-removal list');
  return text.replace(anchor, `${missing.join('\n')}\n${anchor}`);
});

update('chrome/browser/web_applications/os_integration/web_app_shortcut_linux.cc', text => {
  let result = text;
  if (!result.includes('TMB does not create web-app desktop shortcuts.')) {
    const pattern = /void CreatePlatformShortcuts\(const base::FilePath& \/\*web_app_path\*\/,\s*const ShortcutLocations& creation_locations,\s*ShortcutCreationReason \/\*creation_reason\*\/,\s*const ShortcutInfo& shortcut_info,\s*CreateShortcutsCallback callback\) \{[\s\S]*?\n\}(?=\n\nShortcutLocations GetAppExistingShortCutLocationImpl)/;
    if (!pattern.test(result)) throw new Error('Could not find Linux web-app shortcut creation function');
    result = result.replace(pattern, `void CreatePlatformShortcuts(const base::FilePath&,
                             const ShortcutLocations&,
                             ShortcutCreationReason,
                             const ShortcutInfo&,
                             CreateShortcutsCallback callback) {
  // TMB does not create web-app desktop shortcuts.
  std::move(callback).Run(true);
}`);
  }
  if (!result.includes('TMB does not recreate web-app desktop shortcuts.')) {
    const pattern = /void UpdatePlatformShortcuts\([\s\S]*?\n\}(?=\n\nvoid DeleteAllShortcutsForProfile)/;
    if (!pattern.test(result)) throw new Error('Could not find Linux web-app shortcut update function');
    result = result.replace(pattern, `void UpdatePlatformShortcuts(const base::FilePath&,
                             const std::u16string&,
                             std::optional<ShortcutLocations>,
                             ResultCallback callback,
                             const ShortcutInfo&) {
  // TMB does not recreate web-app desktop shortcuts.
  std::move(callback).Run(Result::kOk);
}`);
  }
  return result;
});

// The TMB build has no GLib. Since web-app desktop launchers are disabled,
// restore Chromium's original no-GLib behavior and remove the custom serializer.
update('chrome/browser/shell_integration_linux.cc', text => {
  let result = text;
  if (!result.includes('TMB no-GLib desktop-entry fallback')) return result;
  result = result.replace(
    '// Quote a string such that it appears as one verbatim argument for the Exec',
    '#if defined(USE_GLIB)\n// Quote a string such that it appears as one verbatim argument for the Exec');
  result = result.replace(
    '  return quoted_path;\n}\n\n#if defined(USE_GLIB)\nconst char kDesktopEntry[]',
    '  return quoted_path;\n}\n#endif\n\n#if defined(USE_GLIB)\nconst char kDesktopEntry[]');
  const fallback = /#else\n  \/\/ TMB no-GLib desktop-entry fallback[\s\S]*?  return output;\n#endif\n\}/;
  if (!fallback.test(result)) throw new Error('Could not find custom no-GLib desktop-entry fallback');
  result = result.replace(fallback, '#else\n  NOTIMPLEMENTED();\n  return std::string();\n#endif\n}');
  return result;
});

process.stdout.write('Web-app installation UI and shortcut generation are disabled for TMB.\n');

update('ui/menus/tmb_commands.h', text => {
  const anchor = '    case 40002:  // IDC_CREATE_SHORTCUT';
  const cases = ['    case 40254:  // IDC_INSTALL_PWA', '    case 34055:  // IDC_OPEN_IN_PWA_WINDOW'];
  const missing = cases.filter(value => !text.includes(value));
  if (!missing.length) return text;
  if (!text.includes(anchor)) throw new Error('TMB removed command list missing');
  return text.replace(anchor, missing.join('\n') + '\n' + anchor);
});
