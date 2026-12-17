import { execFileSync } from 'node:child_process';
import { lstatSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join, resolve, relative } from 'node:path';
import { format as prettier } from 'prettier';
import * as sqlCst from 'prettier-plugin-sql-cst';
// Unmodified Bend formatter, Apache-2.0 (BEND-LICENSE).
// https://github.com/bendlang/bend/blob/1ecc06bef25b00675a275423b7a2ba26e7275a46/tools/bend-fmt-lsp/src/formatter.ts
import { formatBend } from './Format/formatter.ts';
import { parse } from 'libpg-query';

const ignored = new Set(['build', 'node_modules', 'Gen', 'Gen.bend', 'generated', 'vendor', 'dist']);
function collect(path, files) {
  const stat = lstatSync(path);
  if (stat.isDirectory()) {
    for (const entry of readdirSync(path, { withFileTypes: true })) {
      if (entry.name.startsWith('.') || ignored.has(entry.name)) continue;
      if (entry.isDirectory() || (entry.isFile() && entry.name.endsWith('.bend')))
        collect(join(path, entry.name), files);
    }
  } else if (stat.isFile() && path.endsWith('.bend')) files.add(path);
  else throw Error('Expected a .bend file or directory: ' + path);
}

// Treat Bend expressions, attribute values and text as opaque. Prettier sees
// neutral block elements so HTML recovery rules cannot restructure BWF tags.
async function html(node, slice, indent, newline) {
  const parts = [];
  function token(mask, value, text = false) {
    parts.push({ mask, value, text });
  }
  function visit([name, start, opening, end, attrs, children]) {
    token('<div', '<' + name);
    for (const [key, values] of attrs) {
      let field = key;
      if (values.length) {
        const [[a, b]] = values;
        field += '=' + (["'", '"'].includes(slice(a - 1, a)) ? slice(a - 1, b + 1) : slice(a, b));
      }
      token('a'.repeat(field.length), field);
    }
    if (opening === end) {
      token('/>', slice(opening - 2, opening) === '/>' ? '/>' : '>');
      return;
    }
    token('>', '>');
    for (const child of children) {
      if (child.length === 6) visit(child);
      else {
        const value = slice(...child);
        // Only whitespace containing a newline is discarded by HtmlSyntax.
        if (!/^[ \t\r\n]*$/.test(value) || !value.includes('\n'))
          token('x'.repeat(value.length), value, !value.startsWith('{'));
      }
    }
    token('</div>', '</' + name + '>');
  }
  visit(node);
  const input = parts.map(({ mask }) => (mask.startsWith('a') ? ' ' : '') + mask).join('');
  const layout = await prettier(input, {
    parser: 'html',
    htmlWhitespaceSensitivity: 'ignore',
    printWidth: Math.max(40, 100 - indent.length),
  });
  let result = '',
    offset = 0,
    afterText = false;
  for (const { mask, value, text } of parts) {
    const next = layout.indexOf(mask, offset);
    const gap = layout.slice(offset, next);
    if (next < 0 || gap.trim()) throw Error('Unexpected HTML formatter output');
    if (!text && !afterText && gap.includes('\n')) result += newline + indent + gap.split('\n').at(-1);
    else if (mask.startsWith('a') || value === '/>') result += ' ';
    result += value;
    offset = next + mask.length;
    afterText = text;
  }
  if (layout.slice(offset).trim()) throw Error('Unexpected trailing HTML');
  return result;
}

async function tree(sql) {
  return JSON.stringify(await parse(sql), (key, value) =>
    ['location', 'stmt_location', 'stmt_len', 'list_start', 'list_end'].includes(key)
      ? undefined
      : value,
  );
}

async function query([start, end, tokens, args], slice, indent, newline) {
  const prefix = slice(start, end);
  const begin = prefix.indexOf('"""') + 3;
  let cursor = start + [...prefix.slice(0, begin)].length;
  let index = 0;
  // Give Prettier the real width of each interpolation. PostgreSQL treats
  // $0001 and $1 as the same parameter. Quoted text and comments stay intact.
  const pieces = tokens.map((token) => {
    if (args[index]?.[1] !== cursor) {
      cursor += [...token].length;
      return { mask: token, value: token };
    }
    const [code] = args[index++];
    const tail = slice(cursor + 2, end);
    const before = tail.length - tail.trimStart().length;
    const close = tail.indexOf('}', before + code.length);
    if (close < 0 || token !== '$' + index) throw Error('Invalid SQL parameter');
    const value = '${' + tail.slice(0, close + 1);
    const width = [...value].length;
    cursor += width;
    return { mask: '$' + String(index).padStart(width - 1, '0'), value };
  });
  if (index !== args.length || cursor !== end - 3) throw Error('SQL parameter or token mismatch');
  const original = tokens.join('');
  const body = await prettier(pieces.map(({ mask }) => mask).join(''), {
    plugins: [sqlCst],
    parser: 'postgresql',
    printWidth: Math.max(40, 100 - indent.length - 2),
    sqlWrap: 'collapse',
    sqlParamTypes: ['$nr'],
    sqlKeywordCase: 'preserve',
    sqlLiteralCase: 'preserve',
    sqlTypeCase: 'preserve',
    sqlCanonicalSyntax: false,
    sqlFinalSemicolon: false,
    embeddedLanguageFormatting: 'off',
  });
  if ((await tree(original)) !== (await tree(body))) throw Error('PostgreSQL parse tree changed');

  // Only take whitespace from Prettier. Restore source expressions verbatim.
  const line = newline + indent + '  ';
  let result = prefix.slice(0, begin) + line;
  let at = 0;
  for (const { mask, value } of pieces) {
    if (!mask.trim()) continue;
    const next = body.indexOf(mask, at);
    if (next < 0 || body.slice(at, next).trim()) throw Error('SQL formatter changed a token');
    result += body.slice(at, next).replaceAll('\n', line) + value;
    at = next + mask.length;
  }
  if (body.slice(at).trim()) throw Error('Unexpected trailing SQL');
  return result + newline + indent + '"""';
}

async function format(path, source, parser) {
  const [tags, queries] = JSON.parse(
    execFileSync(parser, [path], { encoding: 'utf8', maxBuffer: 32 << 20 }),
  );
  const chars = [...source];
  const slice = (a, b) => chars.slice(a, b).join('');
  const newline = source.includes('\r\n') ? '\r\n' : '\n';
  const regions = [
    ...tags.map((item) => [item[1], item[3], html, item]),
    ...queries.map((item) => [item[0], item[1], query, item]),
  ].sort((a, b) => a[0] - b[0]);
  if (!regions.length) return formatBend(source);

  // A single operand per region keeps Bend's indentation stack intact.
  let marker = 'BwfFormatRegion';
  while (source.includes(marker)) marker += '_';
  let offset = 0,
    masked = '';
  for (const [i, [start, end]] of regions.entries()) {
    if (start < offset) throw Error('Overlapping HTML and SQL');
    masked += slice(offset, start) + marker + i + '_';
    offset = end;
  }
  const formatted = formatBend(masked + slice(offset));
  let output = '';
  offset = 0;
  for (const [i, [, , render, item]] of regions.entries()) {
    const placeholder = marker + i + '_';
    const start = formatted.indexOf(placeholder, offset);
    if (start < 0) throw Error('Bend formatter lost an embedded expression');
    const indent = formatted.slice(formatted.lastIndexOf('\n', start) + 1, start).match(/^[ \t]*/)[0];
    output += formatted.slice(offset, start) + (await render(item, slice, indent, newline));
    offset = start + placeholder.length;
  }
  return output + formatted.slice(offset);
}

async function run(args) {
  if (args.includes('--help') || args.includes('-h')) {
    console.log(
      'Usage: bwf fmt [--check] [FILE | DIRECTORY ...]\nFormat .bend files in place. --check lists differences without writing.',
    );
    return;
  }
  const check = args.includes('--check');
  const paths = args.filter((arg) => arg !== '--check');
  const files = new Set();
  for (const path of paths.length ? paths : [process.env.BWF_PROJECT_ROOT]) {
    if (path.startsWith('-')) throw Error('Unknown option: ' + path);
    collect(resolve(path), files);
  }
  const parser = execFileSync(join(import.meta.dirname, 'bend-tool'), ['Format', '--binary'], {
    encoding: 'utf8',
  }).trim();
  const changes = new Map();
  for (const path of [...files].sort()) {
    try {
      const source = readFileSync(path, 'utf8');
      const result = await format(path, source, parser);
      if (source !== result) changes.set(path, { source, result });
    } catch (error) {
      throw Error(relative(process.cwd(), path) + ': ' + error.message);
    }
  }
  // A project pass can take long enough for an editor to save another change.
  if (!check) {
    for (const [path, { source }] of changes) {
      if (!lstatSync(path).isFile() || readFileSync(path, 'utf8') !== source)
        throw Error('File changed during formatting: ' + path);
    }
  }
  for (const [path, { result }] of changes) {
    if (!check) writeFileSync(path, result);
    console.log(relative(process.cwd(), path));
  }
  if (check && changes.size) process.exitCode = 1;
}
run(process.argv.slice(2)).catch((error) => {
  console.error('bwf fmt: ' + error.message);
  process.exitCode = 2;
});
