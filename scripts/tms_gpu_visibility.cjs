'use strict';
const fs = require('node:fs');
const file = process.argv[2];
if (!file) throw Error('usage: tms_gpu_visibility.cjs content/browser/BUILD.gn');
const source = fs.readFileSync(file, 'utf8');
const target = 'source_set("browser") {';
if (source.split(target).length !== 2) throw Error('Missing or ambiguous content browser target');
const start = source.indexOf(target);
const listStart = source.indexOf('  visibility = [\n', start);
const listEnd = source.indexOf('\n  ]', listStart);
if (listStart < 0 || listEnd < 0 || source.slice(start, listStart).includes('\n}'))
  throw Error('Missing content browser visibility list');
const list = source.slice(listStart, listEnd);
const anchor = '    "//content/public/browser:browser_sources",';
const marker = '    "//tma:tma_shell",  # TMS DMA-BUF preview bridge.';
if (list.includes(marker)) {
  console.log('TMS GPU shared-image visibility is already configured');
} else {
  if (list.split(anchor).length !== 2) throw Error('Missing or ambiguous public browser visibility entry');
  const updated = source.slice(0, listStart) + list.replace(anchor, anchor + '\n' + marker) + source.slice(listEnd);
  fs.writeFileSync(file, updated);
  console.log('Granted only the TMS shell target access to the GPU shared-image client');
}
