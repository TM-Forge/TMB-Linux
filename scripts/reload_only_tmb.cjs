'use strict';
const fs = require('node:fs');
const path = require('node:path');
const root = process.argv[2];
if (!root) throw Error('usage: reload_only_tmb.cjs CHROMIUM_SRC');
const toolbar = path.join(root, 'chrome/browser/ui/views/toolbar/reload_button.cc');
const accelerators = path.join(root, 'chrome/browser/ui/accelerator_table.cc');
const controller = path.join(root, 'chrome/browser/ui/browser_command_controller.cc');
let source = fs.readFileSync(toolbar, 'utf8');
let keys = fs.readFileSync(accelerators, 'utf8');
let commands = fs.readFileSync(controller, 'utf8');
function replaceFunction(text, signature, next, replacement) {
  const start = text.indexOf(signature);
  const end = text.indexOf(next, start);
  if (start < 0 || end < 0) throw Error('Missing function boundary: ' + signature);
  return text.slice(0, start) + replacement + '\n\n' + text.slice(end);
}
// Replaces both upstream and the previous reload-only patch. Preserve the real
// loading mode internally, but never display or dispatch a toolbar Stop action.
source = replaceFunction(source,
  'void ReloadButton::ChangeMode(Mode mode, bool force) {',
  'bool ReloadButton::GetDevToolsStatusForTesting() const {',
`void ReloadButton::ChangeMode(Mode mode, bool force) {
  // TMB: reload-only icon; unlock only when the active load finishes.
  intended_mode_ = mode;
  double_click_timer_.Stop();
  mode_switch_timer_.Stop();
  SetVisibleMode(Mode::kReload);
  SetEnabled(mode == Mode::kReload);
}`);
const pressStart = source.indexOf('void ReloadButton::ButtonPressed(');
const pressEnd = source.indexOf('void ReloadButton::ExecuteBrowserCommand(', pressStart);
if (pressStart < 0 || pressEnd < 0) throw Error('Missing reload press hook');
let press = source.slice(pressStart, pressEnd);
const guard = '  // TMB: ignore repeated presses until loading completes.\n  if (intended_mode_ == Mode::kStop) return;\n';
const signature = 'void ReloadButton::ButtonPressed(const ui::Event& event) {\n';
if (!press.includes(guard)) {
  if (!press.includes(signature)) throw Error('Missing reload button signature');
  press = press.replace(signature, signature + guard);
}
const stop = press.indexOf('  if (visible_mode_ == Mode::kStop) {');
if (stop >= 0) {
  const end = press.indexOf('  if (!double_click_timer_.IsRunning()) {', stop);
  if (end < 0 || !press.slice(stop, end).includes('IDC_STOP')) throw Error('Missing toolbar stop dispatch');
  press = press.slice(0, stop) + press.slice(end);
}
// No timer-based unlock: the loading notification controls when to enable.
press = press.replace('  if (!double_click_timer_.IsRunning()) {', '  {  // TMB: reload after the loading-state guard.')
  .replace('  {  // TMB: each press reloads, even during an existing load.', '  {  // TMB: reload after the loading-state guard.');
source = source.slice(0, pressStart) + press + source.slice(pressEnd);

const retained = '    {ui::VKEY_R, ui::EF_SHIFT_DOWN | ui::EF_PLATFORM_ACCELERATOR,\n     IDC_RELOAD_BYPASSING_CACHE},';
if (!keys.includes(retained)) throw Error('Missing Ctrl+Shift+R accelerator');
const removeCommands = new Set(['IDC_RELOAD', 'IDC_RELOAD_BYPASSING_CACHE',
  'IDC_RELOAD_CLEARING_CACHE', 'IDC_SHOW_AVATAR_MENU',
  'IDC_SHOW_READING_MODE_KEYBOARD', 'IDC_TAB_SEARCH']);
keys = keys.replace(/^    \{ui::VKEY_[^{}]+?\},/gm, entry => {
  const command = entry.match(/\b(IDC_[A-Z0-9_]+)\s*\},$/)?.[1];
  return removeCommands.has(command) && entry !== retained ? '' : entry;
});

const commandMarker = '  // TMB: reload commands cannot restart a page that is still loading.';
if (!commands.includes(commandMarker)) {
  const anchor = '  // The order of commands in this switch statement must match the function\n';
  if (!commands.includes(anchor)) throw Error('Missing browser command dispatch hook');
  commands = commands.replace(anchor, `${commandMarker}
  if (id == IDC_RELOAD || id == IDC_RELOAD_CLEARING_CACHE ||
      id == IDC_RELOAD_BYPASSING_CACHE) {
    auto* contents = browser_->tab_strip_model()->GetActiveWebContents();
    if (contents && contents->IsLoading()) return;
  }

` + anchor);
}
// Validate every transformation before writing any source file.
fs.writeFileSync(toolbar, source);
fs.writeFileSync(accelerators, keys);
fs.writeFileSync(controller, commands);
console.log('TMB: reload locked while loading; Ctrl+Shift+R only; removed profile/reading/tab-search shortcuts.');
