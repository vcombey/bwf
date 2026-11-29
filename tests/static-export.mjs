import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const exporter = fileURLToPath(new URL('../scripts/static-site.mjs', import.meta.url));

test('static export recovers abandoned locks and keeps an active owner', t => {
  const root = mkdtempSync(join(tmpdir(), 'bwf-static-test-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const framework = join(root, 'framework');
  const project = join(root, 'project');
  const bin = join(root, 'bin');
  const site = join(project, 'site');
  const lock = site + '.bwf-lock';
  for (const dir of [join(framework, 'scripts'), join(project, 'static'), bin, lock]) {
    mkdirSync(dir, { recursive: true });
  }
  writeFileSync(join(project, 'static/site.css'), 'body { color: black }');
  writeFileSync(join(framework, 'scripts/bend-tool'), '#!/bin/sh\nexit 0\n', { mode: 0o755 });
  writeFileSync(join(framework, 'scripts/bwf-compile'), [
    '#!/bin/sh', 'set -eu', 'test "$2" = compile', 'test "$5" = js', 'cp "$1/renderer.cjs" "$4"',
  ].join('\n') + '\n', { mode: 0o755 });
  writeFileSync(join(framework, 'renderer.cjs'), [
    'const { writeFileSync } = require("node:fs");',
    'const dir = process.env.BWF_STATIC_DIR;',
    'writeFileSync(dir + "/routes", "/\\n");',
    'writeFileSync(dir + "/0.html", \'<!doctype html><link rel="stylesheet" href="/static/site.css"><h1>Hello</h1>\');',
  ].join('\n'));
  writeFileSync(join(bin, 'bun'), '#!/bin/sh\nexec "$BWF_TEST_NODE" "$@"\n', { mode: 0o755 });
  const env = { ...process.env, BWF_TEST_NODE: process.execPath, PATH: bin + ':' + process.env.PATH };
  const run = () => spawnSync(process.execPath, [
    exporter, framework, project, '', site, '/my-site', '0', '0', 'js',
  ], { env, encoding: 'utf8' });

  const legacy = run();
  assert.equal(legacy.status, 0, legacy.stderr);
  assert.equal(existsSync(lock), false);
  assert.match(readFileSync(join(site, 'index.html'), 'utf8'), /href="\/my-site\/static\/site\.css"/);
  assert.equal(readFileSync(join(site, 'static/site.css'), 'utf8'), 'body { color: black }');

  mkdirSync(lock);
  const dead = spawnSync(process.execPath, ['-e', ''], { encoding: 'utf8' });
  assert.equal(dead.status, 0);
  writeFileSync(join(lock, dead.pid + '-' + randomUUID()), '');
  const stale = run();
  assert.equal(stale.status, 0, stale.stderr);
  assert.equal(existsSync(lock), false);

  mkdirSync(lock);
  const owner = join(lock, process.pid + '-' + randomUUID());
  writeFileSync(owner, '');
  const active = run();
  assert.equal(active.status, 1);
  assert.match(active.stderr, /Another export is running/);
  assert.equal(existsSync(owner), true);
  assert.equal(existsSync(join(site, '.nojekyll')), true);
});
