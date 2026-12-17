// Development commands never take their target from DATABASE_URL.
import { execFileSync, spawn, spawnSync } from 'node:child_process';
import { existsSync, readFileSync, realpathSync, renameSync, unlinkSync, writeFileSync, linkSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { randomUUID } from 'node:crypto';
import { createInterface } from 'node:readline';

const root = resolve(import.meta.dir, '..');
const project = process.env.BWF_PROJECT_ROOT;
const app = project === root ? join(root, 'examples/canonical') : project;
const state = join(project, '.bwf');
const data = join(state, 'postgres');
const fixtures = join(app, 'Fixtures.sql');
const migrations = existsSync(join(app, 'Migrations')) ? join(app, 'Migrations') : join(app, 'Application/Migrations');
const tools = join(root, 'scripts/bend-tool');
const id = randomUUID().replaceAll('-', '');
const usage = 'Usage: bwf db check | reset [--no-fixtures] | dump | console';
const [command, ...args] = process.argv.slice(2);
const read = file => readFileSync(file, 'utf8');
const run = (exe, ...argv) => execFileSync(exe, argv, { encoding: 'utf8', stdio: ['ignore','pipe','inherit'] }).trim();
const pgTool = (dir, name) => existsSync(join(dir, name)) ? join(dir, name) : name;
const literal = value => "'" + value.replaceAll("'", "''") + "'";

function invoke(file, argv, url, stdio = 'inherit') {
  const env = {...process.env, DATABASE_URL: url};
  const result = spawnSync(file, argv, {env, stdio});
  if (result.error) throw result.error;
  if (result.status !== 0) throw Error('Failed: ' + argv[0]);
}

function initialize(url, directory, source = fixtures, test = false) {
  const argv = ['Migrate', migrations, directory, join(root, 'scripts/refresh_triggers.sql')];
  if (source && existsSync(source)) argv.push(source);
  // Keep stdout available for the test program's JSON or text output.
  invoke(tools, argv, url, test ? ['inherit', 2, 2] : 'inherit');
}

// The existing compiler supervisor owns its private socket and cleans up on EOF.
async function isolated(pg, source, test = false) {
  const owner = spawn(tools, ['BuildPostgres', pg], {stdio:['pipe','pipe','inherit']});
  const done = new Promise((resolve, reject) => {
    owner.once('error', reject);
    owner.once('close', resolve);
  });
  try {
    const lines = createInterface({input:owner.stdout});
    const {value: socket} = await lines[Symbol.asyncIterator]().next();
    lines.close();
    if (!socket) throw Error('Cannot create the temporary database.');
    const url = 'postgresql:///postgres?host=' + encodeURIComponent(socket) + '&port=55492&connect_timeout=3';
    initialize(url, join(socket,'postgres'), source, test);
    if (test) invoke(tools, ['Driver', root, ...args], url);
  } finally {
    owner.stdin.end();
    await done;
  }
}

function local(pg) {
  for (const path of [state, data, join(state,'postgres-socket')]) {
    if (existsSync(path) && realpathSync(path) !== path) throw Error('Expected a project-local path: ' + path);
  }
  const url = run(tools, 'BuildPostgres', 'development', data, join(state,'postgres-socket'), '55491');
  const psql = pgTool(pg, 'psql');
  function sql(query, target = url) {
    return execFileSync(psql, ['-XqAt','-v','ON_ERROR_STOP=1','-d',target,'-c',query],
      {encoding:'utf8', maxBuffer:64*1024*1024, stdio:['ignore','pipe','inherit']}).trim();
  }
  if (realpathSync(sql('SHOW data_directory')) !== data) throw Error('Unexpected PostgreSQL data directory.');
  return {url, psql, sql};
}

function claimReset(request, pause) {
  writeFileSync(request, String(process.pid), {flag:'wx'});
  try {
    try { linkSync(request, pause); }
    catch (error) {
      if (error.code !== 'EEXIST') throw error;
      const pid = Number(read(pause));
      if (!Number.isSafeInteger(pid) || pid < 1) throw Error('Invalid reset owner.');
      try { process.kill(pid, 0); throw Error('A database reset is already running.'); }
      catch (probe) { if (probe.code !== 'ESRCH') throw probe; }
      unlinkSync(pause);
      linkSync(request, pause);
    }
  } finally { unlinkSync(request); }
}

function reset({url, sql}, empty) {
  // Build off to the side. The rename pair commits together, even with a live watcher.
  const admin = url.replace('///postgres?', '///template1?');
  const pending = 'bwf_new_' + id;
  const previous = 'bwf_old_' + id;
  const pause = join(state,'db-reset.pid');
  const request = pause + '.' + id;
  let swapped = false, paused = false;
  sql('CREATE DATABASE ' + pending + ' TEMPLATE template0', admin);
  try {
    initialize(url.replace('///postgres?', '///' + pending + '?'), data, empty ? null : fixtures);
    claimReset(request, pause);
    paused = true;
    // Wait for BWF watchers to release their pools. Never disconnect other clients.
    const deadline = Date.now() + 6000;
    while (sql("SELECT count(*) FROM pg_stat_activity WHERE datname='postgres'", admin) !== '0') {
      if (Date.now() >= deadline) throw Error('Close other connections to the local database and retry.');
      Bun.sleepSync(100);
    }
    sql('BEGIN; ALTER DATABASE postgres RENAME TO ' + previous +
        '; ALTER DATABASE ' + pending + ' RENAME TO postgres; COMMIT', admin);
    swapped = true;
    writeFileSync(join(state,'db-generation'), id);
  } finally {
    if (paused) unlinkSync(pause);
    if (!swapped) {
      console.error('The previous database is unchanged.');
      sql('DROP DATABASE ' + pending, admin);
    }
  }
  console.log('Local database ready.');
  sql('DROP DATABASE ' + previous, admin);
}

async function dump(pg, {sql}) {
  const marker = join(app,'.bwf-project');
  const options = existsSync(marker) ? read(marker) : '';
  const excluded = [...options.matchAll(/^fixtures\.exclude=(.*)$/gm)]
    .flatMap(match => match[1].split(',')).map(name => name.trim()).filter(Boolean);
  if (sql("SELECT to_regclass('bwf_migrations') IS NOT NULL") !== 't') throw Error('Run bwf dev first.');
  const before = existsSync(fixtures) ? read(fixtures) : null;
  console.error('Review Fixtures.sql before sharing it. Application rows can contain private data.');
  const query = read(join(root,'scripts/fixtures.sql')).replace('/* exclusions */', () => excluded.map(literal).join(','));
  const tables = JSON.parse(sql(query));
  const remaining = new Map(tables.map(row => [row.oid,row]));
  const output = ['-- Local application data exported by bwf db dump. Review before sharing.'];
  while (remaining.size) {
    const next = [...remaining.values()].find(row => row.parents.every(parent => !remaining.has(parent)));
    if (!next) throw Error('Circular foreign keys: ' + [...remaining.values()].map(row => row.name).join(', '));
    remaining.delete(next.oid);
    if (next.statement) output.push(next.statement);
  }
  const temporary = fixtures + '.' + id;
  writeFileSync(temporary, output.join('\n\n') + '\n', {flag:'wx',mode:0o600});
  try {
    await isolated(pg, temporary);
    if ((existsSync(fixtures) ? read(fixtures) : null) !== before) throw Error('Fixtures.sql changed during export.');
    renameSync(temporary, fixtures);
    console.log('Wrote Fixtures.sql');
  } finally {
    if (existsSync(temporary)) unlinkSync(temporary);
  }
}

async function main() {
  if (['--help','-h'].includes(command)) return console.log(usage);
  if (command === '--test' && args[0] !== 'test') throw Error(usage);
  if (command !== '--test' && (!['check','reset','console','dump'].includes(command) ||
      (args.length && !(command === 'reset' && args.length === 1 && args[0] === '--no-fixtures')))) throw Error(usage);
  const privateDb = command === 'check' || command === '--test';
  const version = join(data,'PG_VERSION');
  const pg = run(tools,'BuildPostgres','locate', !privateDb && existsSync(version) ? version : '');
  if (privateDb) return isolated(pg, fixtures, command === '--test');
  if (command === 'dump' && !existsSync(version)) throw Error('Run bwf dev first.');
  const db = local(pg);
  if (command === 'reset') return reset(db, args.length === 1);
  if (command === 'dump') return dump(pg, db);
  invoke(db.psql, ['-X','-d',db.url], db.url);
}
try { await main(); }
catch (error) { console.error('bwf db: ' + error.message); process.exitCode = 1; }
