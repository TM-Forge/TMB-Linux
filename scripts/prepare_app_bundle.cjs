#!/usr/bin/env node
// Finish app metadata before packaging, ready for /opt/tmos/apps/<app>.
const fs = require('node:fs');
const path = require('node:path');
const {inlineAppBranding} = require('./inline_app_branding.cjs');
const [directoryArg, app, version] = process.argv.slice(2);
if (!directoryArg || !['tmb', 'tmg', 'tml', 'tms'].includes(app) ||
    !/^[A-Za-z0-9][A-Za-z0-9._+-]*$/.test(version || '')) {
  throw new Error('usage: prepare_app_bundle.cjs BUNDLE APP VERSION');
}
const directory = path.resolve(directoryArg);
const desktop = path.join(directory, app.toUpperCase() + '.desktop');
if (!fs.statSync(directory).isDirectory() || !fs.existsSync(desktop)) {
  throw new Error('Missing app bundle or desktop entry: ' + desktop);
}
function transformTree(directory, app, relative = '') {
  const VERSION = version;
  for (const entry of fs.readdirSync(directory, {withFileTypes: true})) {
    const file = path.join(directory, entry.name), rel = path.posix.join(relative, entry.name);
    if (app === 'tmb' && rel === 'extensions') fs.rmSync(file, {recursive: true, force: true});
    else if (entry.isDirectory()) transformTree(file, app, rel);
    else if (entry.isFile()) {
      if (entry.name === 'package.json' && !(app === 'tms' && rel.startsWith('TTS/TikTok/'))) {
        fs.rmSync(file);
      } else if (rel.endsWith('APP_VERSION') || rel.endsWith('TMOS-APP-VERSION')) {
        fs.writeFileSync(file, VERSION + '\n');
      } else if (rel.endsWith('tma.conf')) {
        fs.writeFileSync(file, fs.readFileSync(file, 'utf8').replace(/^version\s*=\s*.*$/gm, `version = ${VERSION}`));
      }
    }
  }
}
function normalizeBundlePermissions(root) {
  const visit = (current) => {
    fs.chmodSync(current, 0o755);
    for (const entry of fs.readdirSync(current, {withFileTypes:true})) {
      const target = path.join(current, entry.name);
      if (entry.isDirectory()) visit(target);
      else if (entry.isFile()) {
        const mode = fs.statSync(target).mode & 0o7777;
        // Preserve explicitly privileged helpers such as Chromium's sandbox,
        // while making ordinary runtime assets readable by the app user.
        const special = mode & 0o6000;
        const executable = Boolean(mode & 0o111);
        fs.chmodSync(target, special | (executable ? 0o755 : 0o644));
      }
    }
  };
  visit(root);
}
inlineAppBranding(directory, app);
transformTree(directory, app);
if (['tmg','tml','tms'].includes(app)) {
  const scriptDir = __dirname;
  const repoRoot = path.resolve(scriptDir, '../../..');
  const appProcess = [path.join(scriptDir, 'app-process.cjs'), path.join(repoRoot, 'App/TMA/scripts/app-process.cjs')]
    .find(candidate => fs.existsSync(candidate));
  if (!appProcess) throw new Error('app-process.cjs is missing');
  fs.copyFileSync(appProcess, path.join(directory, 'app-process.cjs'));
  fs.copyFileSync(path.join(scriptDir, 'managed_app_lifecycle.sh'), path.join(directory, 'managed_app_lifecycle.sh'));
  fs.copyFileSync(path.join(scriptDir, 'app_server_systemd.sh'), path.join(directory, 'app_server_systemd.sh'));
}
fs.writeFileSync(path.join(directory, 'TMOS-APP-VERSION'), version + '\n');
normalizeBundlePermissions(directory);
