#!/usr/bin/env node
'use strict';

// Remove every user-reachable path to Chromium DevTools from TMB:
//   * the developer-tools accelerator table (F12, Ctrl+Shift+I/J/C, Ctrl+U)
//   * the IDC_DEV_TOOLS* commands handled by BrowserCommandController
//   * the "Inspect" item in the page context menu
//
// The DevTools frontend itself is not built (build_tmb.sh sets
// devtools_bundle = false) and tmb://inspect is already outside the WebUI
// allowlist. These edits close the remaining UI entry points.
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(process.argv[2] || '');
if (!process.argv[2]) {
  console.error('Usage: tmb-remove-devtools.cjs CHROMIUM_SRC');
  process.exit(2);
}

function edit(relative, transform) {
  const name = path.join(root, relative);
  if (!fs.existsSync(name)) throw new Error('DevTools removal source not found: ' + name);
  const before = fs.readFileSync(name, 'utf8');
  const after = transform(before, relative);
  if (after !== before) fs.writeFileSync(name, after);
}

function replaceOnce(source, oldText, newText, relative, description, marker) {
  const count = source.split(oldText).length - 1;
  if (count === 0 && marker && source.includes(marker)) return source;
  if (count !== 1) {
    throw new Error('Expected one ' + description + ' in ' + relative + '; found ' + count);
  }
  return source.replace(oldText, newText);
}

// --- accelerator table -------------------------------------------------------
// The map itself stays declared so the file keeps its table shape; it is simply
// no longer registered. [[maybe_unused]] keeps -Wunused-const-variable quiet.
const accelerators = 'chrome/browser/ui/accelerator_table.cc';
edit(accelerators, (source, relative) => {
  const marker = '// TMB does not register developer tools accelerators.';
  if (!source.includes(marker)) {
    source = replaceOnce(
        source,
        '    accelerators->insert(accelerators->begin(),\n'
            + '                         std::begin(kDevToolsAcceleratorMap),\n'
            + '                         std::end(kDevToolsAcceleratorMap));\n',
        '    ' + marker + '\n', relative, 'DevTools accelerator registration');
    source = replaceOnce(
        source,
        'const AcceleratorMapping kDevToolsAcceleratorMap[] = {',
        '[[maybe_unused]] const AcceleratorMapping kDevToolsAcceleratorMap[] = {',
        relative, 'DevTools accelerator table definition');
  }
  return source;
});

// --- browser commands --------------------------------------------------------
const commands = 'chrome/browser/ui/browser_command_controller.cc';
edit(commands, (source, relative) => {
  const marker = '// TMB removes developer tools commands.';
  if (source.includes(marker)) return source;
  return replaceOnce(
      source,
      '    case IDC_DEV_TOOLS:\n'
          + '      ToggleDevToolsWindow(browser_, DevToolsToggleAction::Show(),\n'
          + '                           DevToolsOpenedByAction::kMainMenuOrMainShortcut);\n'
          + '      break;\n'
          + '    case IDC_DEV_TOOLS_CONSOLE:\n'
          + '      ToggleDevToolsWindow(browser_, DevToolsToggleAction::ShowConsolePanel(),\n'
          + '                           DevToolsOpenedByAction::kConsoleShortcut);\n'
          + '      break;\n'
          + '    case IDC_DEV_TOOLS_DEVICES:\n'
          + '      InspectUI::InspectDevices(browser_);\n'
          + '      break;\n'
          + '    case IDC_DEV_TOOLS_INSPECT:\n'
          + '      ToggleDevToolsWindow(browser_, DevToolsToggleAction::Inspect(),\n'
          + '                           DevToolsOpenedByAction::kInspectorModeShortcut);\n'
          + '      break;\n'
          + '    case IDC_DEV_TOOLS_TOGGLE:\n'
          + '      ToggleDevToolsWindow(browser_, DevToolsToggleAction::Toggle(),\n'
          + '                           DevToolsOpenedByAction::kToggleShortcut);\n'
          + '      break;\n',
      '    case IDC_DEV_TOOLS:\n'
          + '    case IDC_DEV_TOOLS_CONSOLE:\n'
          + '    case IDC_DEV_TOOLS_DEVICES:\n'
          + '    case IDC_DEV_TOOLS_INSPECT:\n'
          + '    case IDC_DEV_TOOLS_TOGGLE:\n'
          + '      ' + marker + '\n'
          + '      break;\n',
      relative, 'DevTools command handlers');
});

// --- page context menu -------------------------------------------------------
const contextMenu = 'chrome/browser/renderer_context_menu/render_view_context_menu.cc';
edit(contextMenu, (source, relative) => {
  const marker = '// TMB removes the Inspect Element context-menu item.';
  if (source.includes(marker)) return source;
  return replaceOnce(
      source,
      '  menu_model_.AddItemWithStringId(IDC_CONTENT_CONTEXT_INSPECTELEMENT,\n'
          + '                                  IDS_CONTENT_CONTEXT_INSPECTELEMENT);\n',
      '  ' + marker + '\n', relative, 'Inspect Element context-menu item');
});

// --- browser action items ----------------------------------------------------
edit('chrome/browser/ui/browser_actions.cc', (source) => {
  const marker = '// TMB removes developer tools action items.';
  if (source.includes(marker)) return source;
  let out = source;
  const needle = 'kActionDevTools';
  for (;;) {
    const hit = out.indexOf(needle);
    if (hit < 0) break;
    const start = out.lastIndexOf('root_action_item_->AddChild(', hit);
    const end = out.indexOf('.Build());', hit);
    if (start < 0 || end < 0) break;
    out = out.slice(0, start) + marker + '\n' + out.slice(end + '.Build());'.length);
  }
  return out;
});

// --- Linux global app menu ---------------------------------------------------
edit('chrome/browser/ui/views/frame/dbus_appmenu.cc', (source) => {
  if (source.includes('// TMB removes DevTools menu entries.')) return source;
  return '// TMB removes DevTools menu entries.\n' + source.replace(
      /\{IDC_DEV_TOOLS,[\s\S]*?IDS_DEV_TOOLS_DEVICES\}\}\);/,
      '});');
});

// --- PWA / app window accelerators ------------------------------------------
edit('chrome/browser/ui/views/apps/chrome_native_app_window_views.cc', (source) => {
  if (source.includes('// TMB removes DevTools app-window accelerators.')) return source;
  source = source.replace(
      /\s*\{ui::VKEY_I,[\s\S]*?IDC_DEV_TOOLS_INSPECT\}\}\);/,
      '\n});');
  source = source.replace(
      /\s*case IDC_DEV_TOOLS:[\s\S]*?case IDC_DEV_TOOLS_INSPECT:[\s\S]*?return true;\n/,
      '\n');
  return '// TMB removes DevTools app-window accelerators.\n' + source;
});

// --- command choke point -----------------------------------------------------
edit('chrome/browser/ui/browser_commands.cc', (source) => {
  if (source.includes('// TMB: DevTools is disabled at the choke point.')) return source;
  return source.replace(
      /void ToggleDevToolsWindow\(BrowserWindowInterface\* browser,\n[\s\S]*?\n}\n/,
      'void ToggleDevToolsWindow(BrowserWindowInterface* browser,\n'
          + '                          DevToolsToggleAction action,\n'
          + '                          DevToolsOpenedByAction opened_by) {\n'
          + '  // TMB: DevTools is disabled at the choke point.\n'
          + '  (void)browser;\n  (void)action;\n  (void)opened_by;\n}\n');
});

// --- remote debugging -------------------------------------------------------
edit('chrome/browser/browser_process_impl.cc', (source) => {
  if (source.includes('// TMB: remote debugging is compiled out.')) return source;
  return source.replace(
      /void BrowserProcessImpl::CreateDevToolsProtocolHandler\(\) \{\n  DCHECK_CALLED_ON_VALID_SEQUENCE\(sequence_checker_\);\n/,
      'void BrowserProcessImpl::CreateDevToolsProtocolHandler() {\n'
          + '  DCHECK_CALLED_ON_VALID_SEQUENCE(sequence_checker_);\n'
          + '  // TMB: remote debugging is compiled out.\n#if 0\n')
      .replace(
          /(void BrowserProcessImpl::CreateDevToolsProtocolHandler\(\) \{[\s\S]*?#if 0\n[\s\S]*?)\n}\n/,
          '$1\n#endif\n}\n');
});

// --- remote debugging + inspect WebUI ---------------------------------------
edit('chrome/browser/ui/webui/chrome_web_ui_configs.cc', (source) => {
  if (source.includes('// TMB removes the inspect WebUI.')) return source;
  return '// TMB removes the inspect WebUI.\n'
      + source.split('\n').filter((line) => !line.includes('InspectUIConfig')).join('\n');
});

console.log('TMB DevTools entry points removed (accelerators, commands, context menu).');
