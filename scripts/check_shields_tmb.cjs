// Isolated end-to-end regression fixture. All browser DNS maps to loopback or
// fails; no existing profile or live third-party website is used.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const https = require('node:https');
const http = require('node:http');
const {spawn} = require('node:child_process');
const assert = require('node:assert/strict');

assert.ok(process.argv[2],
  'Pass the isolated binary built with tmb_browser_fixture=true and ozone_platform_headless=true; never use the packaged browser.');
const fixtureRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'tmb-shields-fixture-'));
const binary = path.resolve(process.argv[2]);
// Chromium's public test certificate contains an intentionally public dummy
// key. It is used only by the loopback fixture and is never packaged with TMB.
const source = process.env.TMB_SRC || path.join(os.homedir(), 'chromium-tmb/src');
const certificate = fs.readFileSync(path.join(source, 'net/data/ssl/certificates/ok_cert.pem'));

const probes = {
  domain: ['pubmatic.com', '/domain.js'],
  path: ['000webhost.com', '/images/banners/path.js'],
  type: ['demand.supply', '/type.js'],
  tracker: ['pixel.byspotify.com', '/tracker.js'],
  allowed: ['000webhost.com', '/ordinary/allowed.js'],
};
let hits = [];
let fixturePort;
const handleRequest = (request, response) => {
  const host = request.headers.host.split(':')[0];
  const protocol = request.socket.encrypted ? 'https' : 'http';
  const port = request.socket.localPort;
  hits.push({host, url: request.url});
  response.setHeader('Access-Control-Allow-Origin', '*');
  response.setHeader('Cache-Control', 'no-store');
  if (request.url === '/') {
    response.setHeader('Content-Type', 'text/html');
    const scripts = Object.entries(probes).map(([name, [domain, url]]) =>
      '<script src="' + protocol + '://' + domain + ':' + port + url +
      '" onload="window.loaded.push(\'' + name + '\')"></script>').join('');
    response.end('<!doctype html><html><head><script>window.loaded=[];' +
      'window.ytInitialPlayerResponse={videoDetails:{videoId:"fixture"},' +
      'adPlacements:[{id:1}],playerAds:[{id:2}],adSlots:[{id:3}]};</script>' +
      '</head><body><div class="above-header-advert" id="generic-ad">ad</div>' +
      '<ytd-ad-slot-renderer id="site-ad">ad</ytd-ad-slot-renderer>' +
      '<div id="ordinary-content">content</div>' + scripts +
      '<pre id="report"></pre><script>window.addEventListener("load",async()=>{' +
      'const api=await fetch("/youtubei/v1/player").then(r=>r.json());' +
      'const xhr=await new Promise(resolve=>{const r=new XMLHttpRequest();' +
      'r.open("GET","/youtubei/v1/player?xhr=1");r.responseType="json";' +
      'r.onload=()=>resolve(r.response);r.send();});' +
      'document.querySelector("#report").textContent=JSON.stringify({' +
      'loaded:window.loaded,generic:getComputedStyle(document.querySelector("#generic-ad")).display,' +
      'specific:getComputedStyle(document.querySelector("#site-ad")).display,' +
      'content:getComputedStyle(document.querySelector("#ordinary-content")).display,' +
      'player:window.ytInitialPlayerResponse,api,xhr});});</script></body></html>');
  } else if (request.url.startsWith('/youtubei/v1/player')) {
    response.setHeader('Content-Type', 'application/json');
    response.end(JSON.stringify({
      videoDetails: {videoId: 'fixture-api'},
      adPlacements: [{id: 4}], playerAds: [{id: 5}], adSlots: [{id: 6}],
    }));
  } else {
    response.setHeader('Content-Type', 'text/javascript');
    response.end('/* local fixture resource */');
  }
};
const server = https.createServer({key: certificate, cert: certificate}, handleRequest);
const httpServer = http.createServer(handleRequest);

async function runBrowser(enabled, protocol = 'https') {
  const profile = path.join(fixtureRoot, (enabled ? 'enabled-' : 'disabled-') + protocol);
  const prefix = (enabled ? 'on-' : 'off-') + protocol;
  fs.mkdirSync(path.join(profile, 'Default'), {recursive: true});
  fs.writeFileSync(path.join(profile, 'Default', 'Preferences'), JSON.stringify({
    tmb: {shields: {adblock: enabled, tracking: enabled}},
  }));
  hits = [];
  const mapped = ['youtube.com', ...Object.values(probes).map(x => x[0])];
  const resolver = [...new Set(mapped), '127.0.0.1'].map(host => 'MAP ' + host + ' 127.0.0.1')
    .concat('MAP * ~NOTFOUND').join(', ');
  const args = ['--headless', '--no-sandbox', '--disable-gpu', '--enable-logging=stderr',
    '--disable-features=InitialWebUI,WebUIToolbarProcessOverheadExperiment',
    '--disable-extensions',
    '--disable-background-networking', '--disable-component-update',
    '--disable-sync', '--no-first-run', '--no-default-browser-check',
    '--no-proxy-server', '--ignore-certificate-errors',
    '--user-data-dir=' + profile, '--host-resolver-rules=' + resolver,
    '--log-net-log=' + path.join(fixtureRoot, prefix + '-netlog.json'),
    '--virtual-time-budget=5000', '--dump-dom',
    protocol + '://' + (protocol === 'https' ? 'youtube.com' : '127.0.0.1') +
      ':' + fixturePort + '/'];
  const result = await new Promise((resolve, reject) => {
    const child = spawn(binary, args, {stdio: ['ignore', 'pipe', 'pipe']});
    let stdout = '', stderr = '';
    child.stdout.on('data', data => { stdout += data; });
    child.stderr.on('data', data => { stderr += data; });
    const timeout = setTimeout(() => child.kill('SIGKILL'), 45000);
    child.on('error', reject);
    child.on('close', (code, signal) => {
      clearTimeout(timeout);
      resolve({code, signal, stdout, stderr});
    });
  });
  fs.writeFileSync(path.join(fixtureRoot, prefix + '.html'), result.stdout);
  fs.writeFileSync(path.join(fixtureRoot, prefix + '.stderr'), result.stderr);
  const report = result.stdout.match(/<pre id="report">(.*?)<\/pre>/s);
  assert.equal(result.code, 0, 'headless browser exit (' + result.signal + '); logs: ' + fixtureRoot);
  assert.ok(report, 'fixture loads; logs: ' + fixtureRoot);
  const parsed = JSON.parse(report[1].replaceAll('&amp;', '&'));
  return {enabled, protocol, report: parsed, hits: [...hits]};
}

(async () => {
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  fixturePort = server.address().port;
  const enabled = await runBrowser(true);
  const disabled = await runBrowser(false);
  await new Promise(resolve => httpServer.listen(0, '127.0.0.1', resolve));
  fixturePort = httpServer.address().port;
  const httpEnabled = await runBrowser(true, 'http');
  const httpDisabled = await runBrowser(false, 'http');
  console.log(JSON.stringify({fixtureRoot, enabled, disabled, httpEnabled, httpDisabled}, null, 2));
  for (const name of ['domain', 'path', 'type', 'tracker']) {
    assert.ok(!enabled.report.loaded.includes(name), name + ' blocked');
    assert.ok(disabled.report.loaded.includes(name), name + ' restored with Shields off');
    assert.ok(!httpEnabled.report.loaded.includes(name), name + ' blocked over HTTP');
    assert.ok(httpDisabled.report.loaded.includes(name), name + ' restored over HTTP with Shields off');
  }
  assert.ok(enabled.report.loaded.includes('allowed'), 'ordinary same-host path remains available');
  assert.equal(enabled.report.generic, 'none', 'generic ad hidden');
  assert.notEqual(enabled.report.specific, 'none', 'site-specific ad left to base database rules');
  assert.notEqual(enabled.report.content, 'none', 'ordinary content visible');
  assert.ok('adPlacements' in enabled.report.player,
    'YouTube ad metadata is preserved (no custom YouTube adapter)');
  assert.equal(enabled.report.player.videoDetails.videoId, 'fixture', 'video metadata preserved');
  assert.notEqual(disabled.report.generic, 'none', 'generic ad restored with Shields off');
  assert.notEqual(disabled.report.specific, 'none', 'site ad restored with Shields off');
  assert.ok('adPlacements' in disabled.report.player, 'ad metadata preserved with Shields off');
  for (const kind of ['api', 'xhr']) {
    assert.ok('adPlacements' in enabled.report[kind],
      kind + ' ad descriptors preserved (no custom YouTube adapter)');
    assert.equal(enabled.report[kind].videoDetails.videoId, 'fixture-api', kind + ' content preserved');
    assert.ok('adPlacements' in disabled.report[kind], kind + ' descriptors preserved with Shields off');
  }
  console.log('TMB Shields fixture passed.');
})().catch(error => {
  console.error(error);
  process.exitCode = 1;
}).finally(() => {server.close(); httpServer.close();});
