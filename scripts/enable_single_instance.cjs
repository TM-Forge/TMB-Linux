#!/usr/bin/env node
// Opts one TMA app build into process-lifetime single instance.
//
// Every managed app keeps one browser process per user through
// tma::AcquireSingleInstance(). The same source now also carries the
// activation socket used by TMC, so a repeated Super+C can raise the existing
// window. Safe to re-run on clean trees and on trees patched by the old
// lock-only script.
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const read = (relative) => fs.readFileSync(path.join(root, relative), 'utf8');
const write = (relative, text) => fs.writeFileSync(path.join(root, relative), text);

// A staged managed-app copy must not retain the old activation transport as
// unused source. Keep the shared TMA template assets untouched for other apps.
if (path.basename(root) === 'tma') {
  fs.rmSync(path.join(root, 'assets', 'single-instance'), { recursive: true, force: true });
}

let main = read('tma/app/tma_main.cc');
if (!main.includes('#include "tma/app/tma_single_instance.h"')) {
  const anchor = '#include "tma/app/tma_main_delegate.h"';
  if (!main.includes(anchor)) throw new Error('Missing TMA main include anchor');
  main = main.replace(anchor, anchor + '\n#include "tma/app/tma_single_instance.h"');
}
const beforeDelegate = '  tma::TmaMainDelegate delegate;';
const lockGuard = [
  '  // The five managed TMOS apps keep one browser process per user. A',
  '  // duplicate launch exits successfully without contacting or focusing it,',
  '  // except for --activate, which was already handled above.',
  '  if (tail.empty() && !LaunchedByChromium(tail)) {',
  '    const int owner = tma::AcquireSingleInstance();',
  '    if (owner == 0) return 0;',
  '    if (owner < 0) {',
  '      std::fprintf(stderr, "Cannot acquire the application instance lock.\\n");',
  '      return 1;',
  '    }',
  '  }',
  '',
  beforeDelegate
].join('\n');
if (!main.includes('tma::AcquireSingleInstance()')) {
  if (!main.includes(beforeDelegate)) throw new Error('Missing TMA main delegate anchor');
  main = main.replace(beforeDelegate, lockGuard);
}
write('tma/app/tma_main.cc', main);

// Older copies may still contain the removed activation timer. The socket
// implementation lives in tma_single_instance.{h,cc}; only the timer cleanup
// is retained here so a re-run on a patched tree stays clean.
let partsHeader = read('tma/browser/tma_browser_main_parts.h');
partsHeader = partsHeader.replace(/^#include "base\/timer\/timer\.h"\n/gm, '');
partsHeader = partsHeader.replace(/^  base::RepeatingTimer activation_timer_;\n/gm, '');
write('tma/browser/tma_browser_main_parts.h', partsHeader);

let parts = read('tma/browser/tma_browser_main_parts.cc');
parts = parts.replace(/\n  activation_timer_\.Start\(FROM_HERE, base::Milliseconds\(50\), base::BindRepeating\(\[\] \{[\s\S]*?\n  \}\)\);/g, '');
write('tma/browser/tma_browser_main_parts.cc', parts);

let gn = read('tma/BUILD.gn');
if (!gn.includes('"app/tma_single_instance.cc"')) {
  const anchor = '  sources = [';
  if (!gn.includes(anchor)) throw new Error('Missing TMA BUILD.gn source anchor');
  gn = gn.replace(anchor, anchor + '\n    "app/tma_single_instance.cc",\n    "app/tma_single_instance.h",');
}
write('tma/BUILD.gn', gn);

let delegateHeader = read('tma/browser/tma_platform_delegate.h');
if (!delegateHeader.includes('class Shell;')) {
  delegateHeader = delegateHeader.replace('namespace views {', 'namespace content {\nclass Shell;\n}\n\nnamespace views {');
}
if (!delegateHeader.includes('main_window_closed_')) {
  delegateHeader = delegateHeader.replace(
    '  base::flat_map<content::Shell*, TmaShellData> shell_data_map_;',
    '  base::flat_map<content::Shell*, TmaShellData> shell_data_map_;\n  raw_ptr<content::Shell> main_shell_ = nullptr;\n  bool main_window_closed_ = false;'
  );
}
write('tma/browser/tma_platform_delegate.h', delegateHeader);

let delegate = read('tma/browser/tma_platform_delegate.cc');
for (const include of [
  '#include "base/functional/bind.h"\n',
  '#include "base/location.h"\n',
  '#include "base/task/single_thread_task_runner.h"\n',
]) {
  if (!delegate.includes(include)) delegate = delegate.replace('#include "base/check.h"\n', '#include "base/check.h"\n' + include);
}
if (!delegate.includes('main_shell_ = shell;')) {
  const anchor = '  DCHECK(!shell_data_map_.contains(shell));';
  if (!delegate.includes(anchor)) throw new Error('Missing TMA platform window anchor');
  delegate = delegate.replace(anchor, anchor + '\n  if (!main_shell_ && !main_window_closed_) main_shell_ = shell;');
}
if (!delegate.includes('main_window_closed_ = true;')) {
  const anchor = '  TmaShellData& shell_data = GetShellData(shell);\n  // CloseNow() destroys the widget';
  if (!delegate.includes(anchor)) throw new Error('Missing TMA shell close anchor');
  delegate = delegate.replace(anchor,
    '  const bool closing_main = shell == main_shell_;\n' +
    '  if (closing_main) {\n' +
    '    main_shell_ = nullptr;\n' +
    '    main_window_closed_ = true;\n' +
    '  }\n' +
    '  TmaShellData& shell_data = GetShellData(shell);\n' +
    '  // CloseNow() destroys the widget');
  const closeAnchor = '  shell_data.window_widget->CloseNow();\n  return true;';
  if (!delegate.includes(closeAnchor)) throw new Error('Missing TMA CloseNow anchor');
  delegate = delegate.replace(closeAnchor,
    '  shell_data.window_widget->CloseNow();\n' +
    '  if (closing_main && !content::Shell::windows().empty()) {\n' +
    '    // Close children after this widget/Shell destruction has fully unwound.\n' +
    '    base::SingleThreadTaskRunner::GetCurrentDefault()->PostTask(\n' +
    '        FROM_HERE, base::BindOnce([] { content::Shell::Shutdown(); }));\n' +
    '  }\n' +
    '  return true;');
}
write('tma/browser/tma_platform_delegate.cc', delegate);

console.log('Configured single-instance lock and activation socket.');
