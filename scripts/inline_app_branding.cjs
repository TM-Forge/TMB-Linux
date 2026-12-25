#!/usr/bin/env node
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const START = '<!-- TMOS_BRAND_BEGIN -->';
const END = '<!-- TMOS_BRAND_END -->';
function normalizeSvg(svg) {
  return svg.replace(/<svg\b(?![^>]*\sxmlns\s*=)/,
    '<svg xmlns="http://www.w3.org/2000/svg"');
}

function picture(svg, old = '', fallback = 24) {
  const root = normalizeSvg(svg).match(/<svg\b([^>]*)>([\s\S]*)<\/svg>\s*$/);
  if (!root) throw Error('Invalid branding SVG');
  const width = old.match(/\bwidth="([^"]+)"/)?.[1] || String(fallback);
  const height = old.match(/\bheight="([^"]+)"/)?.[1] || width;
  const attrs = root[1].replace(/\s+(?:width|height|class|aria-hidden|focusable)="[^"]*"/g, '');
  // Preserve the namespace in both standalone assets and inline branding.
  const body = root[2].replace(/\bid="([^"]+)"/g, 'id="tmos-brand-$1"')
    .replace(/url\(#([^)]*)\)/g, 'url(#tmos-brand-$1)')
    .replace(/\bhref="#([^"]+)"/g, 'href="#tmos-brand-$1"');
  return START + '<svg class="tmos-brand-icon" width="' + width + '" height="' + height + '" aria-hidden="true" focusable="false"' + attrs + '>' + body + '</svg>' + END;
}
function replacePictures(html, svg, fallback) {
  return html.replace(/<!-- TMOS_BRAND_BEGIN -->[\s\S]*?<!-- TMOS_BRAND_END -->/g, old => picture(svg, old, fallback))
    .replace(/<img\b[^>]*\bsrc="(?:\/(?:favicon|logo)\.svg|tmb:\/\/resources\/images\/chrome_logo(?:_dark)?\.svg)"[^>]*>/g, old => picture(svg, old, fallback))
    .replace(/<svg\b[^>]*\bclass="tmg-brand-icon"[^>]*>[\s\S]*?<\/svg>/g, old => picture(svg, old, fallback));
}
function save(file, next, changed) {
  if (fs.readFileSync(file, 'utf8') !== next) { fs.writeFileSync(file, next); changed.push(file); }
}
function walk(dir, callback) {
  if (!fs.existsSync(dir)) return;
  for (const entry of fs.readdirSync(dir, {withFileTypes:true})) {
    const file = path.join(dir,entry.name);
    if (entry.isDirectory()) walk(file,callback);
    else if (entry.isFile()) callback(file);
  }
}
function inlineAppBranding(directory, app, tmaRoot) {
  const changed = [];
  if (app === 'tmb') {
    const root = tmaRoot || directory;
    const master = path.join(root,'assets/tmb/icons/tmb-24.svg');
    if (!fs.existsSync(master)) return changed; // Compiled browser package.
    const svg = normalizeSvg(fs.readFileSync(master,'utf8'));
    for (const relative of ['chrome/browser/resources/settings/settings_menu/settings_menu.html.ts','chrome/browser/resources/context_hub/app.html.ts']) {
      const file = path.join(directory,relative); if (!fs.existsSync(file)) continue;
      let html = replacePictures(fs.readFileSync(file,'utf8'),svg,20);
      html = html.replace(/<cr-icon\s+icon="(?:cr|settings):chrome-product"><\/cr-icon>/g, old => picture(svg,old,20));
      html = html.replace(/#about-menu > (?:img|cr-icon)\b/g,'#about-menu > .tmos-brand-icon');
      save(file,html,changed);
    }
    return changed;
  }
  const icon = path.join(directory,['tmg','tml','tms'].includes(app) ? 'public/favicon.svg' : 'web/favicon.svg');
  if (!fs.existsSync(icon)) return changed;
  const svg = normalizeSvg(fs.readFileSync(icon,'utf8'));
  save(icon,svg,changed);
  const fallback = {tmg:20,tml:34,tms:30}[app] || 24;
  const contentDirs = app === 'tmg' ? ['public','tool'] : ['web'];
  for (const sub of contentDirs) walk(path.join(directory,sub),file => {
    if (/\.html?$/.test(file)) {
      let html = replacePictures(fs.readFileSync(file,'utf8'),svg,fallback);
      // Native app identity comes from its desktop icon; do not load a separate
      // namespace-free SVG as an XML favicon document in Chromium.
      html = html.replace(/<link\b[^>]*>/g, tag => /\brel="icon"/.test(tag) && /\bhref="\/favicon\.svg"/.test(tag) ? '<!-- App branding is rendered inline. -->' : tag);
      save(file,html,changed);
    } else if (/\.css$/.test(file)) {
      const css = fs.readFileSync(file,'utf8').replace(/\.(brand|brand-mark|guide-mark) img\b/g,'.$1 .tmos-brand-icon').replace(/\.menubar-brand \.tmg-brand-icon/g,'.menubar-brand .tmos-brand-icon');
      save(file,css,changed);
    }
  });
  const desktopIcon = path.join(directory,'favicon.svg');
  if (fs.existsSync(desktopIcon)) save(desktopIcon,svg,changed);
  return changed;
}
module.exports = {inlineAppBranding, normalizeSvg};
if (require.main === module) {
  const [directory,app,tmaRoot] = process.argv.slice(2);
  if (!directory || !['tmb','tmg','tml','tms'].includes(app)) throw Error('usage: inline_app_branding.cjs ROOT APP [TMA_ROOT]');
  const changed = inlineAppBranding(path.resolve(directory),app,tmaRoot && path.resolve(tmaRoot));
  console.log(app.toUpperCase()+': updated '+changed.length+' branding files.');
}
