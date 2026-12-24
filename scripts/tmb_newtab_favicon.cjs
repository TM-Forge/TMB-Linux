#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(process.argv[2] || process.env.TMB_SRC || path.join(process.env.HOME, 'chromium-tmb/src'));
const rel = 'chrome/browser/ui/webui/chrome_web_ui_controller_factory.cc';
const file = path.join(root, rel);
let source = fs.readFileSync(file, 'utf8');
const old = `  if (page_url.host() == chrome::kChromeUINewTabPageHost ||
      page_url.host() == chrome::kChromeUINewTabHost) {`;
const replacement = `  if (page_url.host() == chrome::kChromeUINewTabPageHost ||
      page_url.host() == chrome::kChromeUINewTabHost ||
      page_url.host() == chrome::kChromeUINewTabPageThirdPartyHost) {`;
if (source.includes(replacement)) process.exit(0);
if (source.split(old).length !== 2) {
  throw new Error(`Could not find the unique New tab favicon routing block in ${rel}`);
}
source = source.replace(old, replacement);
fs.writeFileSync(file, source);
