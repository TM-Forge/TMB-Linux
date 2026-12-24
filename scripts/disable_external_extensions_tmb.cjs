#!/usr/bin/env node
const fs = require('node:fs');
const path = require('node:path');
const file = path.join(process.argv[2], 'chrome/common/chrome_paths.cc');
const source = fs.readFileSync(file, 'utf8');
const marker = '// TMB: external extensions are disabled; do not create extensions/.';
if (!source.includes(marker)) {
  const block = /    case chrome::DIR_EXTERNAL_EXTENSIONS:[\s\S]*?\n      break;/;
  if (!block.test(source)) throw new Error('Missing external-extension path case');
  fs.writeFileSync(file, source.replace(block, `    case chrome::DIR_EXTERNAL_EXTENSIONS:\n      ${marker}\n      return false;`));
}
