import { existsSync, realpathSync, lstatSync, readFileSync, readdirSync, renameSync, unlinkSync, writeFileSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { spawnSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';

const root = resolve(import.meta.dir, '..');
const project = process.env.BWF_PROJECT_ROOT;
const version = process.env.BWF_VERSION;
const [command, ...args] = process.argv.slice(2);
const marker = project && join(project, '.bwf-project');
const read = path => readFileSync(path, 'utf8');
const settings = marker && existsSync(marker) ? read(marker) : '';
const pin = settings.match(/^version=(.*)$/m)?.[1];
const valid = /^\d+\.\d+\.\d+\.\d+$/;

function run(program, argv) {
  const result = spawnSync(program, argv, {stdio:'inherit'});
  if (result.error) throw result.error;
  if (result.status !== 0) process.exit(result.status ?? 1);
}

function doctor() {
  const packaged = existsSync(join(root,'runtime/tools'));
  const checks = [
    ['Bend 2.0.41', existsSync(join(root,'.bwf/toolchains/2.0.41/bin/bend')), 'Run bwf install-compiler.'],
    ['Browser assets', existsSync(join(root,'node_modules/htmx.org/dist/htmx.min.js')), 'Run npm ci in the checkout.'],
    ['HTTP runtime', packaged ? existsSync(join(root,'runtime/effects.node')) : Bun.which('clang'), 'Install Clang.'],
  ];
  if (packaged) {
    checks.push(['YAML', existsSync(join(root,'runtime/libyaml'))]);
    checks.push(['Framework package', existsSync(join(root,'.bwf/bend-lib/names/bend-web-framework@0.1.2.0'))]);
  }
  console.log('BWF ' + version + '   Bun ' + Bun.version);
  console.log('Project   ' + (project || 'outside a project'));
  if (project) {
    checks.push(['Application', existsSync(join(project,'main.bend')), 'Check the project root.']);
    if (settings && !pin) console.log('Unversioned project. Preview with bwf migrate-project.');
    const pg = spawnSync('sh',['-c', '. "$1/scripts/bwf-preflight"; bwf_dev_database "$2"; [ "$BWF_DEV_DATABASE" = 1 ] || exit 3; bwf_require_postgres','doctor',root,project],{encoding:'utf8'});
    if (pg.status === 3) console.log('PostgreSQL   not required');
    else checks.push(['PostgreSQL',pg.status === 0,pg.stderr.trim()]);
  }
  for (const [name, ok, help] of checks) {
    if (ok) console.log('✓ ' + name);
    else {
      console.error('✗ ' + name + '   ' + (packaged && name !== 'PostgreSQL' ? 'Reinstall the BWF bundle.' : help));
      process.exitCode = 1;
    }
  }
}

function* sources(dir) {
  for (const entry of readdirSync(dir, {withFileTypes:true})) {
    if (entry.name.startsWith('.') || ['build','Gen','generated','node_modules','static'].includes(entry.name)) continue;
    const path = join(dir,entry.name);
    if (entry.isDirectory() && !existsSync(join(path,'.bwf-project'))) yield* sources(path);
    if (entry.isFile() && path.endsWith('.bend')) yield path;
  }
}

// Preserve local aliases and recognize the old starter’s HTML asset insertion.
function updated(source, target, legacy, path, types) {
  return source.split('\n').map(line => {
    if (legacy && line.trim() === '{Htmx.assets()}') return line.replace('{Htmx.', '{@Htmx.');
    if (!line.startsWith('import ')) return line;
    if (legacy) {
      line = line.replace(/^import Bwf\.([A-Za-z0-9_]+)(?= as )/, 'import bend-web-framework@'+target+'/$1.bend')
        .replace(/^import (\.\/(?:\.\.\/)*)routes as /,'import $1Gen/Routes.bend as ')
        .replace(/^import ((?:\.\.\/|\.\/)+)openapi\.yaml as /,'import $1'+types+' as ');
    }
    if (types === 'Gen/Types.bend') {
      line = line.replace(/^import ((?:\.\.?\/)+)Gen\.bend(?=\s|$)/, (match, prefix) =>
        resolve(dirname(path),prefix) === project ? 'import '+prefix+types : match);
    }
    return line.replace(/^import bend-web-framework@[0-9.]+\//, 'import bend-web-framework@'+target+'/');
  }).join('\n');
}

async function upgrade(legacy) {
  if (!settings || lstatSync(marker).isSymbolicLink()) throw Error('Expected a regular project marker.');
  const options = args.filter(a => a !== '--apply');
  if (options.length > (legacy ? 0 : 1)) throw Error('Expected an optional version and --apply.');
  if (!legacy && !pin) throw Error('Run bwf migrate-project first.');
  if (legacy && pin) throw Error('Already versioned. Run bwf upgrade.');
  let target = options[0] ?? version;
  if (!legacy && !options.length) {
    if (process.env.BWF_OFFLINE !== '1') {
      const response = await fetch('https://github.com/vcombey/bwf/releases/latest/download/cli-version', {signal:AbortSignal.timeout(10000)});
      if (!response.ok) throw Error('Cannot determine the latest release. Specify an exact version.');
      target = (await response.text()).trim();
    }
    if (target.split('.').slice(0,2).join('.') !== pin.split('.').slice(0,2).join('.'))
      throw Error('New release series. Specify a version to opt in.');
    if (pin.localeCompare(target,'en',{numeric:true}) > 0) target = pin;
  }
  if (!valid.test(target)) throw Error('Expected a four-part version such as 0.1.2.0.');
  // These CLI releases ship the same published BendHub library.
  const library = ['0.1.3.0', '0.1.4.0', '0.1.5.0', '0.1.6.0', '0.1.7.0', '0.1.8.0', '0.1.9.0', '0.1.10.0', '0.1.10.1', '0.1.10.2', '0.1.11.0', '0.1.12.0', '0.1.13.0'].includes(target) ? '0.1.2.0' : target;
  const changes = [];
  const old = join(project,'Gen.bend');
  const previous = existsSync(old) && lstatSync(old).isFile() ? read(old) : '';
  const generated = previous.startsWith('# Generated by Bwf\n');
  const migrate = target.localeCompare('0.1.7.0','en',{numeric:true}) >= 0 && (generated || !existsSync(old));
  const ignore = join(project,'.gitignore');
  if (migrate && existsSync(ignore) && lstatSync(ignore).isFile()) {
    const before = read(ignore);
    const after = /^\/?Gen\/?\r?$/m.test(before)
      ? before.replace(/^\/Gen\.bend(?:\r?\n|$)/m,'')
      : before.replace(/^\/Gen\.bend(?=\r?$)/m,'/Gen/');
    if (after !== before) changes.push({path:ignore,before,after});
  }
  for (const path of sources(project)) {
    if (path === old && generated) continue;
    const before = read(path);
    const after = updated(before, library, legacy, path, migrate ? 'Gen/Types.bend' : 'Gen.bend');
    if (before !== after) changes.push({path,before,after});
  }
  if (migrate && generated) changes.push({path:old,before:previous,after:null});
  const next = pin ? settings.replace(/^version=.*$/m,'version='+target) : settings.trimEnd()+'\nversion='+target+'\n';
  if (settings !== next) changes.push({path:marker,before:settings,after:next});
  if (!changes.length) return console.log('Already on BWF '+target);
  console.log('BWF '+(pin || 'unversioned')+' → '+target);
  for (const {path,before,after} of changes) {
    console.log((after === null ? 'Delete ' : '') + relative(project,path));
    if (after === null) continue;
    const lines = before.split('\n');
    after.split('\n').forEach((line,i) => {
      if (line !== lines[i] && /^(import |version=|\s*\{@Htmx\.)/.test(line)) console.log('  + '+line);
    });
  }
  if (!args.includes('--apply')) return console.log('Preview only. Repeat with --apply to write these changes.');
  if (target !== version) run(join(root,'scripts/install'),['--cache',target]);
  for (const {path,before,after} of changes) {
    if (!lstatSync(path).isFile() || read(path) !== before) throw Error('File changed during upgrade: '+path);
    if (after === null) {
      unlinkSync(path);
      continue;
    }
    const tmp = path+'.'+randomUUID();
    writeFileSync(tmp,after,{flag:'wx',mode:lstatSync(path).mode});
    renameSync(tmp,path);
  }
  console.log('Updated imports and project version. Run bwf check to verify application-specific changes.');
}

try {
  if (command === 'doctor') doctor();
  else if (command === 'self-update') {
    if (args.length) throw Error('Usage: bwf self-update');
    if (process.env.BWF_OFFLINE === '1') throw Error('Self-update requires network access.');
    const launcher = process.env.BWF_LAUNCHER;
    if (launcher && existsSync(launcher) && !realpathSync(launcher).startsWith((process.env.BWF_HOME || join(process.env.HOME,'.bwf'))+'/'))
      throw Error('Use brew upgrade bwf for a Homebrew-managed launcher.');
    run(join(root,'scripts/install'),[]);
  } else await upgrade(command === 'migrate-project');
} catch (error) {
  console.error('BWF: ' + error.message);
  process.exitCode = 1;
}
