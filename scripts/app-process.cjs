#!/usr/bin/env node
'use strict';

// Process identity and shutdown policy shared by the managed apps. A target is revalidated by UID, /proc start time and app path
// immediately before every signal so a reused PID is never signalled.
const fs = require('node:fs/promises');
const path = require('node:path');
const process = require('node:process');

const APPS = [
  { id: 'tmg', name: 'TMG', entry: 'server/server.js', launch: 'run-tmg.sh', timeoutMs: 10000 },
  { id: 'tml', name: 'TML', entry: 'src/index.js', launch: 'run-tml.sh', timeoutMs: 40000 },
  { id: 'tms', name: 'TMS', entry: 'src/index.js', launch: 'run-tms.sh', timeoutMs: 10000 },
];
const CURRENT_UID = process.getuid ? process.getuid() : -1;
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function parseStat(text) {
  const close = text.lastIndexOf(')');
  if (close < 0) return null;
  const fields = text.slice(close + 2).trim().split(/\s+/);
  const ppid = Number(fields[1]);
  const startTime = fields[19];
  if (!Number.isSafeInteger(ppid) || !/^\d+$/.test(startTime || '')) return null;
  return { ppid, startTime };
}

async function readProcess(pid) {
  try {
    const [statText, statusText] = await Promise.all([
      fs.readFile('/proc/' + pid + '/stat', 'utf8'),
      fs.readFile('/proc/' + pid + '/status', 'utf8'),
    ]);
    const stat = parseStat(statText);
    const uid = Number(statusText.match(/^Uid:\s+(\d+)/m)?.[1]);
    if (!stat || uid !== CURRENT_UID) return null;
    const [commandLine, executable, cwd] = await Promise.all([
      fs.readFile('/proc/' + pid + '/cmdline'),
      fs.readlink('/proc/' + pid + '/exe'),
      fs.readlink('/proc/' + pid + '/cwd'),
    ]);
    const args = commandLine.toString().split('\0').filter(Boolean);
    if (!args.length) return null;
    return { pid: Number(pid), ...stat, uid, args, exe: path.resolve(executable), cwd: path.resolve(cwd) };
  } catch {
    return null;
  }
}

async function processSnapshot() {
  let entries;
  try { entries = await fs.readdir('/proc'); } catch (error) {
    throw new Error('Cannot inspect running processes: ' + error.message);
  }
  const pids = entries.filter((entry) => /^\d+$/.test(entry));
  const result = [];
  for (let offset = 0; offset < pids.length; offset += 48) {
    const batch = await Promise.all(pids.slice(offset, offset + 48).map(readProcess));
    result.push(...batch.filter(Boolean));
  }
  return result;
}

function appPathMatches(candidate, appId) {
  const parts = path.resolve(candidate).toLowerCase().split(path.sep).filter(Boolean);
  return parts.some((part, index) => part === appId && ['app', 'apps'].includes(parts[index - 1]));
}

function isNodeRuntimeExecutable(executable) {
  return /^node(?:js)?(?:-\d+(?:\.\d+)*)?$/.test(path.basename(String(executable)).toLowerCase());
}

function serverEntryMatches(info, app) {
  // Fedora's versioned executable name (for example /usr/bin/node-22) is
  // reported by /proc/<pid>/exe even when the launcher invoked `node`.
  if (!isNodeRuntimeExecutable(info.exe)) return false;
  return info.args.some((argument) => {
    if (argument.startsWith('-')) return false;
    const candidate = path.isAbsolute(argument) ? argument : path.resolve(info.cwd, argument);
    return candidate.replaceAll(path.sep, '/').endsWith('/' + app.entry) && appPathMatches(candidate, app.id);
  });
}

function uiRootMatches(info, app) {
  const base = path.basename(info.exe).toLowerCase();
  return (base === app.id || base === 'tma')
    && appPathMatches(info.exe, app.id)
    && !info.args.some((argument) => argument.startsWith('--type='));
}

function launcherMatches(info, app) {
  return info.args.some((argument) => {
    if (path.basename(argument) !== app.launch) return false;
    const candidate = path.isAbsolute(argument) ? argument : path.resolve(info.cwd, argument);
    return appPathMatches(candidate, app.id);
  });
}

async function lockHeld(file) {
  let stat;
  try { stat = await fs.stat(file); }
  catch (error) { if (error.code === 'ENOENT') return false; throw error; }
  const device = BigInt(stat.dev);
  const major = Number(((device >> 8n) & 0xfffn) | ((device >> 32n) & ~0xfffn));
  const minor = Number((device & 0xffn) | ((device >> 12n) & ~0xffn));
  const lockKey = `${major.toString(16).padStart(2, '0')}:${minor.toString(16).padStart(2, '0')}:${stat.ino}`;
  const records = await fs.readFile('/proc/locks', 'utf8');
  return records.split('\n').some((line) => line.includes('FLOCK') && line.trim().split(/\s+/).includes(lockKey));
}

async function lockStates(app) {
  const runtime = process.env.XDG_RUNTIME_DIR;
  if (!runtime) throw new Error('XDG_RUNTIME_DIR is not set');
  const [launchLock, instanceLock] = await Promise.all([
    lockHeld(path.join(runtime, app.name + '.launch.lock')),
    lockHeld(path.join(runtime, app.name + '.instance.lock')),
  ]);
  return { launchLock, instanceLock };
}

function target(info, kind, app) {
  return { pid: info.pid, startTime: info.startTime, uid: info.uid, appId: app.id, kind };
}

function identify(info, app) {
  if (serverEntryMatches(info, app)) return 'server';
  if (uiRootMatches(info, app)) return 'ui';
  if (launcherMatches(info, app)) return 'launcher';
  return null;
}

async function getAppServices() {
  const processes = await processSnapshot();
  const locks = new Map(await Promise.all(APPS.map(async (app) => {
    try { return [app.id, { ...(await lockStates(app)), available:true, error:null }]; }
    catch (error) { return [app.id, { launchLock:false, instanceLock:false, available:false, error:error.message || String(error) }]; }
  })));
  return APPS.map((app) => {
    const roots = processes.map((info) => ({ info, kind: identify(info, app) })).filter((item) => item.kind);
    const serverRoots = roots.filter((item) => item.kind === 'server');
    const uiRoots = roots.filter((item) => item.kind === 'ui');
    const launcherRoots = roots.filter((item) => item.kind === 'launcher');
    const lock = locks.get(app.id);
    const stopPids = [
      ...launcherRoots.map((item) => target(item.info, item.kind, app)),
      ...uiRoots.map((item) => target(item.info, item.kind, app)),
      ...serverRoots.map((item) => target(item.info, item.kind, app)),
    ];
    return {
      id: app.id,
      name: app.name,
      serverRunning: serverRoots.length > 0,
      serverPids: serverRoots.map((item) => item.info.pid),
      uiRunning: uiRoots.length > 0,
      uiPids: uiRoots.map((item) => item.info.pid),
      launcherRunning: launcherRoots.length > 0,
      launcherPids: launcherRoots.map((item) => item.info.pid),
      launchLockRunning: lock.launchLock,
      instanceLockRunning: lock.instanceLock,
      lockRunning: lock.launchLock || lock.instanceLock,
      running: roots.length > 0 || lock.launchLock || lock.instanceLock,
      available: lock.available,
      error: lock.error,
      stopPids: [...new Map(stopPids.map((item) => [item.pid, item])).values()],
    };
  });
}

async function alreadyRunning(appId, excludePid = process.pid) {
  const app = APPS.find((item) => item.id === appId);
  if (!app) throw new Error('Unknown app: ' + appId);
  const processes = await processSnapshot();
  // Resident backends are expected to be alive even when no window is open.
  // A second launch must still be allowed to open a window; only an existing
  // UI or launcher counts as "already running".
  if (processes.some((info) => {
    if (info.pid === excludePid) return false;
    const kind = identify(info, app);
    return kind && kind !== 'server';
  })) return true;
  return lockHeld(path.join(requireRuntime(), app.name + '.instance.lock'));
}

function requireRuntime() {
  const runtime = process.env.XDG_RUNTIME_DIR;
  if (!runtime) throw new Error('XDG_RUNTIME_DIR is not set');
  return runtime;
}

async function sameTarget(targetInfo) {
  const info = await readProcess(targetInfo.pid);
  if (!info || info.uid !== CURRENT_UID || info.startTime !== targetInfo.startTime) return null;
  const app = APPS.find((item) => item.id === targetInfo.appId);
  if (!app || identify(info, app) !== targetInfo.kind) return null;
  return info;
}

async function executeStopPlan(plan, timeoutMs = null) {
  const app = APPS.find((item) => item.id === plan.appId);
  if (!app) throw new Error('Unknown app: ' + plan.appId);
  const timeout = Number.isFinite(timeoutMs) ? Math.max(0, timeoutMs) : app.timeoutMs;
  for (const item of plan.pids) {
    const current = await sameTarget(item);
    if (!current) continue;
    try { process.kill(item.pid, 'SIGTERM'); } catch { /* process exited between verification and signal */ }
  }

  const deadline = Date.now() + timeout;
  let alive = [];
  do {
    alive = [];
    for (const item of plan.pids) if (await sameTarget(item)) alive.push(item);
    if (!alive.length || Date.now() >= deadline) break;
    await sleep(Math.min(200, Math.max(1, deadline - Date.now())));
  } while (true);

  let killed = 0;
  for (const item of alive) {
    if (!await sameTarget(item)) continue;
    try { process.kill(item.pid, 'SIGKILL'); killed += 1; } catch { /* process exited between verification and signal */ }
  }
  return { signalled: plan.pids.length, killed };
}

async function planStopApp(appId) {
  const app = APPS.find((item) => item.id === appId);
  if (!app) return null;
  const service = (await getAppServices()).find((item) => item.id === app.id);
  return service ? { appId: app.id, pids: service.stopPids } : null;
}

async function planCloseWindow(appId) {
  const plan = await planStopApp(appId);
  if (!plan) return null;
  return {
    appId: plan.appId,
    pids: plan.pids.filter((item) => item.kind !== 'server'),
  };
}

async function stopApp(appId, timeoutMs = null, excludePid = 0) {
  const plan = await planStopApp(appId);
  if (!plan) throw new Error('Unknown app: ' + appId);
  plan.pids = plan.pids.filter((item) => item.pid !== Number(excludePid));
  return executeStopPlan(plan, timeoutMs);
}

module.exports = { APPS, isNodeRuntimeExecutable, getAppServices, planStopApp, planCloseWindow, executeStopPlan, alreadyRunning, stopApp };

if (require.main === module) {
  const [command, appId, timeoutArg, excludeArg] = process.argv.slice(2);
  (async () => {
    if (command === 'running') {
      const running = await alreadyRunning(appId, Number(timeoutArg) || process.pid);
      process.stdout.write(running ? '1\n' : '0\n');
      if (!running) process.exitCode = 10;
      return;
    }
    if (command === 'stop-delayed') {
      await sleep(300);
      await stopApp(appId, timeoutArg === undefined || timeoutArg === '' ? null : Number(timeoutArg), Number(excludeArg) || 0);
      return;
    }
    if (command === 'stop') {
      await stopApp(appId, timeoutArg === undefined || timeoutArg === '' ? null : Number(timeoutArg), Number(excludeArg) || 0);
      return;
    }
    if (command === 'status') {
      process.stdout.write(JSON.stringify((await getAppServices()).find((item) => item.id === appId) || null) + '\n');
      return;
    }
    process.stderr.write('usage: app-process.cjs running|stop|stop-delayed|status APP_ID [TIMEOUT_MS] [EXCLUDE_PID]\n');
    process.exitCode = 2;
  })().catch((error) => {
    process.stderr.write('app-process: ' + error.message + '\n');
    process.exitCode = 1;
  });
}

