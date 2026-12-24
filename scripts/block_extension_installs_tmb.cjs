#!/usr/bin/env node
'use strict';

// TMB does not ship extension support. The Chrome Web Store still offers
// "Add to Chrome"/"Download extension", which can reach Chromium's CRX
// download and Web Store install paths. This patch blocks both paths and shows
// a clear "not supported" warning instead of installing anything.

const fs = require('node:fs');
const path = require('node:path');

const root = process.argv[2];
if (!root) throw new Error('usage: block_extension_installs_tmb.cjs chromium-src');

const file = (relative) => path.join(root, relative);
const read = (relative) => fs.readFileSync(file(relative), 'utf8');
const write = (relative, value) => fs.writeFileSync(file(relative), value);

function insertStrings() {
  const relative = 'chrome/app/generated_resources.grd';
  let text = read(relative);
  const marker = 'TMB does not support browser extensions or themes.';
  if (text.includes(marker)) return;
  const anchor = '      <message name="IDS_DOWNLOAD_BUBBLE_CONTINUE_INSECURE_FILE"';
  if (text.split(anchor).length - 1 !== 1) {
    throw new Error(`expected one download-bubble anchor in ${file(relative)}`);
  }
  const block = [
    '      <message name="IDS_TMB_EXTENSIONS_NOT_SUPPORTED_TITLE"',
    '               desc="Title of the TMB warning shown when a browser extension or theme install is attempted.">',
    '        Not supported',
    '      </message>',
    '      <message name="IDS_TMB_EXTENSIONS_NOT_SUPPORTED"',
    '               desc="TMB warning shown when a browser extension or theme install is attempted.">',
    `        ${marker}`,
    '      </message>',
    '',
  ].join('\n');
  text = text.replace(anchor, block + anchor);
  write(relative, text);
}

function addMessageBoxInclude() {
  const relative = 'chrome/browser/download/chrome_download_manager_delegate.cc';
  let text = read(relative);
  if (text.includes('#include "chrome/browser/ui/simple_message_box.h"')) return;
  const anchor = '#include "chrome/browser/ui/chrome_pages.h"\n';
  if (text.split(anchor).length - 1 !== 1) {
    throw new Error(`expected one chrome_pages include in ${file(relative)}`);
  }
  text = text.replace(anchor, anchor + '#include "chrome/browser/ui/simple_message_box.h"\n');
  write(relative, text);
}

function blockCrxDownloads() {
  const relative = 'chrome/browser/download/chrome_download_manager_delegate.cc';
  let text = read(relative);
  if (text.includes('TMB blocks extension and theme downloads.')) return;
  const anchor = [
    'bool ChromeDownloadManagerDelegate::ShouldOpenDownload(',
    '    DownloadItem* item,',
    '    content::DownloadOpenDelayedCallback callback) {',
    '',
  ].join('\n');
  if (text.split(anchor).length - 1 !== 1) {
    throw new Error(`expected one ShouldOpenDownload signature in ${file(relative)}`);
  }
  const block = [
    anchor,
    '#if BUILDFLAG(ENABLE_EXTENSIONS_CORE)',
    '  if (extensions::util::IsExtensionDownload(*item)) {',
    '    // TMB blocks extension and theme downloads.',
    '    item->Cancel(/*user_cancel=*/true);',
    '    chrome::ShowWarningMessageBoxAsync(',
    '        gfx::NativeWindow(),',
    '        l10n_util::GetStringUTF16(IDS_TMB_EXTENSIONS_NOT_SUPPORTED_TITLE),',
    '        l10n_util::GetStringUTF16(IDS_TMB_EXTENSIONS_NOT_SUPPORTED));',
    '    return true;',
    '  }',
    '#endif',
    '',
  ].join('\n');
  text = text.replace(anchor, block);
  write(relative, text);
}

function blockWebstoreInstalls() {
  const relative = 'chrome/browser/extensions/webstore_standalone_installer.cc';
  let text = read(relative);
  const marker = 'TMB rejects Web Store extension installs.';
  const start = 'void WebstoreStandaloneInstaller::BeginInstall() {';
  const end = '\n}\n\n//\n// Private interface implementation.';
  const replacement = [
    start,
    '  // TMB rejects Web Store extension installs.',
    '  AddRef();',
    '  CompleteInstall(webstore_install::NOT_PERMITTED,',
    '                  "TMB does not support browser extensions or themes.");',
  ].join('\n');
  if (text.includes(`${replacement}\n}`)) return;
  const left = text.indexOf(start);
  const right = text.indexOf(end, left + start.length);
  if (left < 0 || right < 0) {
    throw new Error(`expected one BeginInstall body in ${file(relative)}`);
  }
  text = text.slice(0, left) + replacement + text.slice(right);
  write(relative, text);
}

insertStrings();
addMessageBoxInclude();
blockCrxDownloads();
blockWebstoreInstalls();
process.stdout.write('TMB extension installs and CRX downloads are blocked.\n');
