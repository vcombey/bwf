import { spawnSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import {
  cpSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, readdirSync,
  realpathSync, renameSync, rmSync, rmdirSync, unlinkSync, writeFileSync,
} from 'node:fs';
import { basename, dirname, join, relative, resolve, sep } from 'node:path';
import { parse, serialize } from 'parse5';

const marker = '.bwf-static-site';
const markerContents = 'BWF static site\n';
const renderOrigin = 'https://bwf-static.invalid';
const urlAttributes = new Set([
  'href', 'src', 'action', 'formaction', 'poster', 'cite',
  'hx-get', 'hx-post', 'hx-put', 'hx-patch', 'hx-delete',
]);

function run(program, args, options = {}) {
  const result = spawnSync(program, args, { stdio: 'inherit', ...options });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(program + ' failed (' + (result.signal ?? result.status) + ')');
}

function segments(path) {
  if (!path.startsWith('/') || /[?#\\\s]/u.test(path) || path.includes('//')) {
    throw new Error('Expected an absolute URL path: ' + path);
  }
  return path.split('/').filter(Boolean).map(part => {
    const name = decodeURIComponent(part);
    if (name === '.' || name === '..' || /[/\\\u0000-\u001f\u007f]/u.test(name)) {
      throw new Error('Invalid path segment in ' + path);
    }
    return name;
  });
}

function pagePaths(rendered) {
  const manifest = join(rendered, 'routes');
  if (!existsSync(manifest)) throw new Error('The entry point must call StaticSite.export');
  const paths = readFileSync(manifest, 'utf8').split('\n');
  if (paths.at(-1) === '') paths.pop();
  if (paths.length === 0 || (paths.length === 1 && paths[0] === '')) {
    throw new Error('Declare at least one path to export');
  }
  const files = new Set();
  return paths.map((path, index) => {
    const parts = segments(path);
    if (parts[0] === 'static') throw new Error('The /static path is reserved for public assets');
    const file = join(...parts, 'index.html');
    if (files.has(file)) throw new Error('Multiple routes produce ' + file);
    files.add(file);
    return { path, file, source: join(rendered, index + '.html') };
  });
}

function publicUrl(value, page, mount, routes) {
  const raw = value.trim();
  if (!raw || /^(#|\?|\/\/|[a-z][a-z\d+.-]*:)/i.test(raw)) return value;
  const url = new URL(raw, renderOrigin + page);
  if (url.origin !== renderOrigin) return value;
  const path = routes.get(url.pathname) ?? url.pathname;
  return mount + path + url.search + url.hash;
}

function rewrite(node, page, mount, routes) {
  for (const attr of node.attrs ?? []) {
    if (urlAttributes.has(attr.name) || (node.tagName === 'object' && attr.name === 'data')) {
      attr.value = publicUrl(attr.value, page, mount, routes);
    }
  }
  for (const child of node.childNodes ?? []) rewrite(child, page, mount, routes);
  if (node.content) rewrite(node.content, page, mount, routes);
}

function emitSite(rendered, site, assets, mount) {
  const pages = pagePaths(rendered);
  const routes = new Map(pages.map(({ path }) => {
    const bare = new URL(path, renderOrigin).pathname.replace(/\/$/, '');
    return [bare, bare + '/'];
  }));
  for (const { path, file, source } of pages) {
    const document = parse(readFileSync(source, 'utf8'));
    rewrite(document, path, mount, routes);
    const target = join(site, file);
    mkdirSync(dirname(target), { recursive: true });
    writeFileSync(target, serialize(document));
  }
  if (existsSync(assets)) {
    cpSync(assets, join(site, 'static'), {
      recursive: true,
      filter(source) {
        const info = lstatSync(source);
        if (!info.isFile() && !info.isDirectory()) throw new Error('Cannot export public asset ' + source);
        return true;
      },
    });
  }
  writeFileSync(join(site, '.nojekyll'), '');
  writeFileSync(join(site, marker), markerContents);
  return pages.length;
}

function contains(parent, child) {
  const path = relative(parent, child);
  return path === '' || (!path.startsWith('..' + sep) && path !== '..');
}

function outputExists(output) {
  const info = lstatSync(output, { throwIfNoEntry: false });
  if (!info) return false;
  if (info.isDirectory()) {
    if (readdirSync(output).length === 0) return true;
    const mark = join(output, marker);
    if (lstatSync(mark, { throwIfNoEntry: false })?.isFile() && readFileSync(mark, 'utf8') === markerContents) {
      return true;
    }
  }
  throw new Error('Refusing to replace an existing directory or file: ' + output);
}

function ownerIsRunning(pid) {
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    if (error.code === 'ESRCH') return false;
    if (error.code === 'EPERM') return true;
    throw error;
  }
}

function lockOutput(path, output) {
  const pending = mkdtempSync(path + '-');
  const owner = process.pid + '-' + randomUUID();
  try {
    writeFileSync(join(pending, owner), '');
    while (true) {
      try {
        // A nonempty directory cannot be replaced. Publishing the owner
        // with the directory also makes interrupted legacy empty locks recoverable.
        renameSync(pending, path);
        break;
      } catch (error) {
        if (error.code !== 'EEXIST' && error.code !== 'ENOTEMPTY') throw error;
      }
      const info = lstatSync(path, { throwIfNoEntry: false });
      if (!info) continue;
      if (!info.isDirectory()) throw new Error('Invalid export lock: ' + path);
      let owners;
      try {
        owners = readdirSync(path);
      } catch (error) {
        if (error.code === 'ENOENT') continue;
        throw error;
      }
      if (owners.length === 0) continue;
      const match = /^(\d+)-[a-f\d-]{36}$/.exec(owners[0]);
      if (owners.length !== 1 || !match || Number(match[1]) < 1 || Number(match[1]) > 0x7fffffff) {
        throw new Error('Invalid export lock: ' + path);
      }
      if (ownerIsRunning(Number(match[1]))) throw new Error('Another export is running for ' + output);
      try {
        // Only remove the exact stale owner. A concurrent claimant has a
        // different file and its nonempty directory will survive our retry.
        unlinkSync(join(path, owners[0]));
      } catch (error) {
        if (error.code !== 'ENOENT') throw error;
      }
    }
  } finally {
    rmSync(pending, { recursive: true, force: true });
  }
  return () => {
    unlinkSync(join(path, owner));
    try {
      rmdirSync(path);
    } catch (error) {
      // Another exporter can replace the empty directory before rmdir.
      if (!['ENOENT', 'ENOTEMPTY', 'EEXIST'].includes(error.code)) throw error;
    }
  };
}

function generate(framework, project, entryOption, outputOption, basePath, fresh, usePackage, target = 'js') {
  const entry = entryOption || (project === framework ? 'guide/Static.bend' : 'static.bend');
  const mount = basePath ? segments(basePath).map(part => '/' + encodeURIComponent(part)).join('') : '';
  const desired = outputOption ? resolve(outputOption) : join(project, 'build', 'site');
  if (desired === dirname(desired)) throw new Error('Choose a directory below the filesystem root');
  mkdirSync(dirname(desired), { recursive: true });
  const parent = realpathSync(dirname(desired));
  const output = join(parent, basename(desired));
  const assets = join(project, 'static');
  if (contains(output, realpathSync(project)) || contains(assets, output) || contains(output, assets)) {
    throw new Error('Choose an output outside the project source and public assets');
  }
  const unlock = lockOutput(output + '.bwf-lock', output);
  let scratch;
  let keepScratch = false;
  try {
    const replacing = outputExists(output);
    scratch = mkdtempSync(join(parent, '.bwf-static-'));
    const rendered = join(scratch, 'rendered');
    const site = join(scratch, 'site');
    const previous = join(scratch, 'previous');
    const renderer = join(scratch, target === 'js' ? 'renderer.js' : 'renderer');
    mkdirSync(rendered);
    mkdirSync(site);
    run(join(framework, 'scripts', 'bend-tool'), ['Assets', 'build', framework]);
    console.log('Bwf static: compiling ' + entry + ' (' + target + ')');
    run(join(framework, 'scripts', 'bwf-compile'), [framework, 'compile', entry, renderer, target, fresh, usePackage]);
    console.log('Bwf static: rendering pages');
    const options = { cwd: project, env: { ...process.env, BWF_STATIC_DIR: rendered }, timeout: 60000 };
    if (target === 'js') run('bun', [renderer], options);
    else run(renderer, [], options);
    const count = emitSite(rendered, site, assets, mount);
    if (project === framework && resolve(project, entry) === join(framework, 'guide/Static.bend')) {
      run('node', [join(framework, 'guide/export-journal.mjs'), join(site, 'static/singularity')]);
    }

    if (replacing) renameSync(output, previous);
    try {
      renameSync(site, output);
    } catch (error) {
      if (replacing) {
        keepScratch = true;
        try {
          renameSync(previous, output);
          keepScratch = false;
        } catch {
          throw new Error('Could not restore the previous export. It is at ' + previous, { cause: error });
        }
      }
      throw error;
    }
    console.log('Exported ' + count + ' pages to ' + output);
  } finally {
    try {
      if (scratch && !keepScratch) rmSync(scratch, { recursive: true, force: true });
    } finally {
      unlock();
    }
  }
}

try {
  generate(...process.argv.slice(2));
} catch (error) {
  console.error('bwf static: ' + error.message);
  process.exitCode = 1;
}
