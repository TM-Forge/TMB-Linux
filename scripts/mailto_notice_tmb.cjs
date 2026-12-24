'use strict';
const fs = require('node:fs');
const path = require('node:path');
const root = process.argv[2];
if (!root) throw Error('usage: mailto_notice_tmb.cjs CHROMIUM_SRC');
const file = path.join(root, 'chrome/browser/external_protocol/external_protocol_handler.cc');
const buildFile = path.join(root, 'chrome/browser/external_protocol/BUILD.gn');
let source = fs.readFileSync(file, 'utf8');
let build = fs.readFileSync(buildFile, 'utf8');
const marker = '// TMB: mail links are notice-only; never dispatch them to the OS.';
if (!source.includes(marker)) {
  const hooks = [
    ['void ExternalProtocolHandler::LaunchUrl(', 'web_contents_getter.Run()'],
    ['void ExternalProtocolHandler::LaunchUrlWithoutSecurityCheck(', 'web_contents'],
  ];
  for (const [signature, contents] of hooks) {
    const start = source.indexOf(signature);
    const anchor = source.indexOf('  // Escape the input scheme', start);
    if (start < 0 || anchor < 0 || source.slice(start, anchor).includes('\n}\n')) {
      throw Error('Cannot locate mailto interception hook: ' + signature);
    }
    const guard = `  ${marker}
  if (url.SchemeIs("mailto")) {
    content::WebContents* tmb_contents = ${contents};
    if (g_accept_requests && tmb_contents) {
      g_accept_requests = false;
      chrome::ShowWarningMessageBoxAsync(
          tmb_contents->GetTopLevelNativeWindow(), u"Email",
          u"Please open your email app and compose and send the email yourself.");
    }
    return;
  }

`;
    source = source.slice(0, anchor) + guard + source.slice(anchor);
  }
  const include = '#include "chrome/browser/external_protocol/external_protocol_handler.h"';
  if (!source.includes(include)) throw Error('Missing external protocol include');
  source = source.replace(include, include + '\n#include "chrome/browser/ui/simple_message_box.h"');
}
const dependency = '    "//chrome/browser/ui:simple_message_box_headers",';
if (!build.includes(dependency)) {
  const anchor = '    "//chrome/browser/ui/browser_window",';
  if (!build.includes(anchor)) throw Error('Cannot locate external protocol UI dependency');
  build = build.replace(anchor, anchor + '\n' + dependency);
}
// Validate both transformations before writing either file.
fs.writeFileSync(file, source);
fs.writeFileSync(buildFile, build);
console.log('TMB mailto links display a notice without launching an external app.');
