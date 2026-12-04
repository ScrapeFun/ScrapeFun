#!/usr/bin/env node

const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { setTimeout: sleep } = require('node:timers/promises');

const composeLabel = 'com.docker.compose.';
const versionLabel = 'org.opencontainers.image.version';
const roleLabel = 'io.scrapefun.image-role';
const imagePattern = /^haoweil\/scrapefun-updater@sha256:[a-f0-9]{64}$/;
const servicePattern = /^[A-Za-z0-9][A-Za-z0-9_.-]*$/;
const idPattern = /^[a-f0-9]{64}$/;
const usage = 'Usage: refresh-docker-updater.cjs --app-container NAME --image haoweil/scrapefun-updater@sha256:DIGEST [--updater-service updater] [--apply] -- -p PROJECT --project-directory DIR -f FILE [-f FILE ...] [--env-file FILE ...]';

const probe = String.raw`const fs = require('node:fs');
const path = require('node:path');
const app = process.argv[1] === 'app';
const port = Number(process.env[app ? 'PORT' : 'UPDATER_PORT'] || (app ? 8096 : 4182));
if (!Number.isInteger(port) || port < 1 || port > 65535) process.exit(1);
const recovery = !app && fs.existsSync(path.resolve(process.env.UPDATER_PROJECT_DIR || process.cwd(), '.updater-recovery'));
fetch('http://127.0.0.1:' + port + (app ? '/api/system/status' : '/health'), { signal: AbortSignal.timeout(4000) })
  .then(async response => {
    if (!response.ok) process.exit(1);
    const status = await response.json();
    process.stdout.write(JSON.stringify(app
      ? { configured: status.ready === true && status.isConfigured === true }
      : { idle: status.ok === true && status.status === 'idle', recovery }));
  })
  .catch(() => process.exit(1));`;

function fail(message) {
  throw new Error(message);
}

function parseArgs(args) {
  const separator = args.indexOf('--');
  if (separator < 0) fail(usage);
  const options = { updaterService: 'updater', apply: false };
  for (let index = 0; index < separator; index++) {
    const flag = args[index];
    if (flag === '--apply') {
      options.apply = true;
      continue;
    }
    const key = { '--app-container': 'appContainer', '--image': 'image', '--updater-service': 'updaterService' }[flag];
    const value = args[++index];
    if (!key || index >= separator || !value || value.startsWith('-')) fail(usage);
    options[key] = value;
  }
  if (!options.appContainer || !servicePattern.test(options.appContainer) || !servicePattern.test(options.updaterService)
      || !imagePattern.test(options.image)) fail(usage);

  const composeArgs = args.slice(separator + 1);
  const files = [];
  let project, directory;
  for (let index = 0; index < composeArgs.length; index += 2) {
    const [flag, value] = composeArgs.slice(index, index + 2);
    if (!value || value.startsWith('-') || /[\r\n\0]/.test(value)) fail(usage);
    if (flag === '-f' || flag === '--file') {
      if (value.includes(',')) fail('Compose file paths cannot contain a comma.');
      files.push(value);
    } else if ((flag === '-p' || flag === '--project-name') && !project) {
      project = value;
    } else if (flag === '--project-directory' && !directory) {
      directory = value;
    } else if (flag !== '--env-file' && flag !== '--profile') {
      fail('Unrecognized or repeated Compose option: ' + flag);
    }
  }
  if (!/^[a-z0-9][a-z0-9_-]*$/.test(project) || !directory || !files.length) fail(usage);
  return { ...options, composeArgs, project, directory, files };
}

function docker(args, { env = process.env, timeout = 20_000 } = {}) {
  return spawnSync('docker', args, { env, timeout, encoding: 'utf8', windowsHide: true, maxBuffer: 8 * 1024 * 1024 });
}

function label(container, name) {
  return container.Config?.Labels?.[name];
}

function samePath(actual, expected, platform) {
  if (!actual || !expected) return false;
  if (platform === 'win32') return path.win32.resolve(actual).toLowerCase() === path.win32.resolve(expected).toLowerCase();
  return path.resolve(actual) === path.resolve(expected);
}

function bindSource(source, platform) {
  const desktop = source.match(/^\/(?:run\/desktop\/mnt\/host|host_mnt)\/([a-z])(?:\/|$)(.*)/i);
  if (platform === 'win32' && desktop) return path.win32.normalize(desktop[1] + ':/' + desktop[2]).toLowerCase();
  if (platform === 'win32' && /^[a-z]:[/\\]/i.test(source)) return path.win32.normalize(source).toLowerCase();
  return path.posix.normalize(source);
}

function guardMountArgument(mount) {
  let source = mount.Type === 'bind' ? mount.Source : mount.Name;
  if (mount.Type === 'bind' && /^[a-z]:[/\\]/i.test(source)) source = source.replaceAll('\\', '/');
  if (!source || [source, mount.Destination].some(value => /[,"\r\n\0]/.test(value))) {
    fail('The updater workspace mount cannot be passed to the isolated lock guard.');
  }
  return 'type=' + mount.Type + ',source=' + source + ',target=' + mount.Destination + ',readonly';
}

function appFingerprint(app) {
  const mounts = app.Mounts.map(({ Type, Name, Source, Destination, RW }) => [Type, Name, Source, Destination, RW]);
  mounts.sort((first, second) => first[3].localeCompare(second[3]));
  return JSON.stringify([app.Id, app.Image, app.State.StartedAt, app.State.Running, mounts]);
}

function parseVersion(value) {
  return /^\d+\.\d+\.\d+$/.test(value) ? value.split('.').map(Number) : null;
}

function compareVersions(first, second) {
  return first[0] - second[0] || first[1] - second[1] || first[2] - second[2];
}

async function refresh(args, { run = docker, report = console.log, wait = sleep, platform = process.platform } = {}) {
  const options = parseArgs(args);
  const { appContainer, updaterService, image, apply, composeArgs, project, directory, files } = options;
  const pinnedEnv = { ...process.env, SCRAPETAB_UPDATER_IMAGE: image };
  const call = (command, message, settings) => {
    const result = run(command, settings);
    if (result.status !== 0) fail(message);
    return result.stdout.trim();
  };
  const json = (command, message, settings) => JSON.parse(call(command, message, settings));
  const inspect = name => json(['inspect', '--type', 'container', '--format', '{{json .}}', name], 'Cannot inspect the selected container.');
  const compose = (command, message) => call(['compose', ...composeArgs, ...command], message, { env: pinnedEnv, timeout: 65_000 });
  const composeService = service => {
    const id = compose(['ps', '--all', '--quiet', service], 'Cannot identify the running Compose service ' + service + '.');
    if (!idPattern.test(id)) fail('Expected exactly one existing Compose container for ' + service + '.');
    return inspect(id);
  };

  const app = inspect(appContainer);
  const appService = label(app, composeLabel + 'service');
  const actualFiles = (label(app, composeLabel + 'project.config_files') || '').split(',');
  if (!app.State?.Running || !appService || !servicePattern.test(appService) || appService === updaterService || label(app, roleLabel) !== 'app') {
    fail('The selected container is not a running ScrapeFun app service.');
  }
  if (label(app, composeLabel + 'project') !== project
      || !samePath(label(app, composeLabel + 'project.working_dir'), directory, platform)
      || files.length !== actualFiles.length
      || files.some((file, index) => !samePath(file, actualFiles[index], platform))) {
    fail('Use the running app’s actual Compose project, working directory and ordered file list.');
  }
  if (composeService(appService).Id !== app.Id) fail('Compose resolves a different app container.');
  const fingerprint = appFingerprint(app);
  const checkApp = () => {
    if (appFingerprint(inspect(app.Id)) !== fingerprint) fail('The app container or its mounts changed during the check.');
    if (!json(['exec', app.Id, 'node', '-e', probe, 'app'], 'Cannot check app setup status.').configured) {
      fail('The app is not serving an existing configured database. Recover the original data before replacing the updater.');
    }
  };

  const updater = composeService(updaterService);
  if (!updater.State?.Running || label(updater, composeLabel + 'project') !== project
      || label(updater, composeLabel + 'service') !== updaterService || label(updater, roleLabel) !== 'updater') {
    fail('The existing updater must be a running ScrapeFun updater in the selected Compose project.');
  }
  const updaterEnv = new Map((updater.Config.Env || []).map(line => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1)]));
  const workspace = updaterEnv.get('UPDATER_PROJECT_DIR') || updater.Config.WorkingDir;
  const workspaceMount = updater.Mounts
    .filter(mount => workspace === mount.Destination || workspace?.startsWith(mount.Destination + '/'))
    .sort((first, second) => second.Destination.length - first.Destination.length)[0];
  if (!workspace || !path.posix.isAbsolute(workspace) || path.posix.normalize(workspace) !== workspace
      || !workspaceMount?.RW || !['bind', 'volume'].includes(workspaceMount.Type)) {
    fail('Cannot locate the updater workspace on a shared persistent mount.');
  }
  const guardMount = guardMountArgument(workspaceMount);
  const checkUpdater = id => {
    const { idle, recovery } = json(['exec', id, 'node', '-e', probe, 'updater'], 'Cannot check the updater status.');
    if (!idle || recovery) fail('An update is running or a recovery point is pending. Leave the updater in place.');
  };
  const rendered = JSON.parse(compose(['config', '--format', 'json'], 'Cannot resolve the Compose configuration.'));
  const nextUpdater = rendered.services?.[updaterService];
  if (nextUpdater?.image !== image) fail('Compose must resolve the updater image from SCRAPETAB_UPDATER_IMAGE.');
  if ((nextUpdater.environment?.UPDATER_PROJECT_DIR || nextUpdater.working_dir || workspace) !== workspace) {
    fail('Compose resolves a different updater workspace.');
  }
  const nextMount = nextUpdater.volumes?.find(mount => mount.target === workspaceMount.Destination);
  const sameWorkspaceSource = nextMount?.source && (workspaceMount.Type === 'bind'
    ? bindSource(nextMount.source, platform) === bindSource(workspaceMount.Source, platform)
    : rendered.volumes?.[nextMount.source]?.name === workspaceMount.Name);
  if (nextMount?.type !== workspaceMount.Type || nextMount.read_only || !sameWorkspaceSource) {
    fail('Compose resolves a different updater workspace mount.');
  }
  for (const [key, value] of updaterEnv) {
    if (key.startsWith('UPDATER_') && String(nextUpdater.environment?.[key] ?? '') !== value) {
      fail('Compose resolves a different updater setting: ' + key + '.');
    }
  }
  checkApp();
  checkUpdater(updater.Id);
  report('Verified app ' + app.Id.slice(0, 12) + ' and updater ' + updater.Id.slice(0, 12) + ' in ' + project + '.');
  if (!apply) {
    report('Plan only. The updater image will be verified and used for the sidecar when applied.');
    return;
  }

  call(['pull', image], 'Cannot pull the pinned updater image.', { timeout: 900_000 });
  const pinned = json(['image', 'inspect', '--format', '{{json .}}', image], 'Cannot inspect the pinned updater image.');
  const version = parseVersion(label(pinned, versionLabel));
  if (!pinned.RepoDigests?.includes(image) || !version || compareVersions(version, [0, 8, 10]) < 0
      || label(pinned, roleLabel) !== 'updater') {
    fail('The pinned image must be an official ScrapeFun Docker updater version 0.8.10 or newer.');
  }
  if (updater.Image === pinned.Id) {
    report('This updater image is already running.');
    return;
  }
  const installedVersion = parseVersion(label(updater, versionLabel));
  if (installedVersion && compareVersions(version, installedVersion) < 0) fail('The pinned image would downgrade the updater.');

  let guard = '';
  try {
    guard = call(['run', '--detach', '--rm', '--pull', 'never', '--network', 'none', '--read-only',
      '--cap-drop', 'ALL', '--security-opt', 'no-new-privileges', '--mount', guardMount,
      '--entrypoint', 'sh', image, '-ceu', 'exec 8<"$1"; flock -n 8; echo LOCKED; exec sleep 240', 'sh', workspace],
    'Cannot start the update lock guard.');
    if (!idPattern.test(guard)) fail('Cannot identify the update lock guard.');
    let locked = false;
    for (let attempt = 0; attempt < 20; attempt++) {
      const result = run(['logs', guard]);
      if (result.status !== 0) break;
      locked = result.stdout.trim() === 'LOCKED';
      if (locked) break;
      await wait(250);
    }
    if (!locked) fail('Cannot hold the existing updater lock. Try again after the current operation finishes.');
    if (composeService(updaterService).Id !== updater.Id) fail('The updater changed before replacement.');
    checkUpdater(updater.Id);
    checkApp();
    compose(['up', '-d', '--no-deps', '--pull', 'never', '--force-recreate', updaterService], 'Compose could not replace the updater. Inspect it before retrying.');
    const next = composeService(updaterService);
    if (!next.State?.Running || next.Image !== pinned.Id
        || label(next, composeLabel + 'project') !== project || label(next, roleLabel) !== 'updater') {
      fail('The replacement updater does not match the pinned image and Compose project.');
    }
    let ready = false;
    for (let attempt = 0; attempt < 12; attempt++) {
      const result = run(['exec', next.Id, 'node', '-e', probe, 'updater'], { timeout: 6_000 });
      if (result.status === 0) {
        const { idle, recovery } = JSON.parse(result.stdout);
        if (idle && !recovery) {
          ready = true;
          break;
        }
      }
      await wait(500);
    }
    if (!ready) fail('The replacement updater is not idle and ready. Inspect it before retrying.');
    checkApp();
  } finally {
    try {
      if (appFingerprint(inspect(app.Id)) !== fingerprint) fail('The app container or its mounts changed.');
    } finally {
      if (idPattern.test(guard)) run(['rm', '-f', guard]);
    }
  }
  report('Updater replaced. The existing configured app container and its mounts are unchanged.');
}

if (require.main === module) {
  const args = process.argv.slice(2);
  if (args.length === 1 && args[0] === '--help') console.log(usage);
  else refresh(args).catch(error => {
    console.error('Error: ' + error.message);
    process.exitCode = 1;
  });
}

module.exports = { refresh };
