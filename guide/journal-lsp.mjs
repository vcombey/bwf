// The release exposes bend2/semanticDocument v1. Pin the bytes, including on cache hits.
import { execFileSync, spawn } from 'node:child_process'
import { createHash } from 'node:crypto'
import { mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'
import { pathToFileURL } from 'node:url'

const release = 'v0.7.1'
const platforms = {
  'darwin-arm64': ['aarch64-apple-darwin', '3e671efbf24c561b278883620e14bc36474323dd1922ed097f1a39e721e990b1'],
  'darwin-x64': ['x86_64-apple-darwin', 'ffaa8f41c242a58ebb630195b03d7ecad0ce2f8a69a4c089063400109916c3d0'],
  'linux-arm64': ['aarch64-unknown-linux-gnu', 'd35b8c5e3c39a7d518f184b3b2c20cfb81f9d90bfd0a58713c2111ca73ec362b'],
  'linux-x64': ['x86_64-unknown-linux-gnu', '0ba0487a96594a1853de4ae7dd2c383257739afb31504249fdba4038077fb049'],
}

function executable(root) {
  const platform = platforms[process.platform + '-' + process.arch]
  if (!platform) throw Error('No pinned bend2-lsp for this platform')
  const [target, digest] = platform
  const asset = 'bend2-lsp-' + target
  const cache = join(root, '.bwf', 'tools')
  const binary = join(cache, asset + '-' + release)
  const valid = path => createHash('sha256').update(readFileSync(path)).digest('hex') === digest
  try {
    if (valid(binary)) return binary
  } catch (error) {
    if (error.code !== 'ENOENT') throw error
  }
  mkdirSync(cache, { recursive: true })
  const dir = mkdtempSync(join(cache, 'download-'))
  try {
    const url = 'https://github.com/IlyaGulya/bend2-lsp-rs/releases/download/' + release + '/' + asset
    const path = join(dir, asset)
    writeFileSync(path, execFileSync('curl', ['-fsSL', '--retry', '2', '--max-time', '60', url],
      { maxBuffer: 16 << 20 }), { mode: 0o755 })
    if (!valid(path)) throw Error('Invalid SHA-256 for ' + asset)
    renameSync(path, binary)
    return binary
  } finally {
    rmSync(dir, { recursive: true })
  }
}

// Replace BWF SQL blocks with a call in the analysis copy. Preserve line and
// UTF-16 offsets, including the projection type and arguments after the SQL.
function forAnalysis(source) {
  return source.replace(/\bsql (?:as [\w.]+ )?"""[\s\S]*?"""/g, block =>
    block.slice(0, block.indexOf('"""')).replace(/^sql /, 'sql(').replace(/^sql\(as /, 'sql(   ') +
    block.slice(block.indexOf('"""'), -1).replace(/[^\r\n]/g, ' ') + ')')
}

// Only one outstanding request. Content-Length counts bytes, not JS characters.
async function* messages(stream) {
  let buffer = Buffer.alloc(0)
  for await (const chunk of stream) {
    buffer = Buffer.concat([buffer, chunk])
    for (;;) {
      const end = buffer.indexOf('\r\n\r\n')
      if (end < 0) break
      const size = Number(buffer.toString('ascii', 0, end).match(/Content-Length: (\d+)/i)[1])
      if (buffer.length < end + 4 + size) break
      yield JSON.parse(buffer.toString('utf8', end + 4, end + 4 + size))
      buffer = buffer.subarray(end + 4 + size)
    }
  }
}

async function analyze(root, files) {
  const binary = executable(root)
  const dir = mkdtempSync(join(tmpdir(), 'journal-'))
  let server
  try {
    const paths = Object.keys(files).filter(path => path.endsWith('.bend'))
    for (const path of paths) {
      mkdirSync(dirname(join(dir, path)), { recursive: true })
      writeFileSync(join(dir, path), forAnalysis(files[path]))
    }
    const uri = path => pathToFileURL(join(dir, path)).href
    const names = new Map(paths.map(path => [uri(path), path]))
    server = spawn(binary, [], { cwd: dir, env: { HOME: dir, PATH: '/usr/bin:/bin' },
      timeout: 60000, stdio: ['pipe', 'pipe', 'inherit'] })
    const replies = messages(server.stdout)
    let sequence = 0
    function send(method, params, id) {
      const body = JSON.stringify({ jsonrpc: '2.0', id, method, params })
      server.stdin.write('Content-Length: ' + Buffer.byteLength(body) + '\r\n\r\n' + body)
    }
    async function request(method, params) {
      send(method, params, ++sequence)
      for (;;) {
        const { value, done } = await replies.next()
        if (done) throw Error('bend2-lsp stopped during ' + method)
        if (value.id !== sequence) continue
        if (value.error) throw Error(method + ': ' + value.error.message)
        return value.result
      }
    }
    await request('initialize', { processId: null, rootUri: uri(''), capabilities: {} })
    send('initialized', {})
    const entries = ['main.bend', 'LAWS.bend', 'PROOF.bend']
    for (const path of entries) {
      send('textDocument/didOpen', { textDocument: { uri: uri(path), languageId: 'bend',
        version: 1, text: forAnalysis(files[path]) } })
    }
    const docs = new Map()
    for (const path of paths) {
      const doc = await request('bend2/semanticDocument', {
        textDocument: { uri: uri(path) }, rootUri: uri(entries.includes(path) ? path : 'main.bend'),
      })
      if (doc.schemaVersion !== 1 || !doc.declarations.length) throw Error('Cannot index ' + path)
      docs.set(path, doc)
    }
    await request('shutdown')
    send('exit')
    return { docs, names }
  } finally {
    server?.kill()
    rmSync(dir, { recursive: true })
  }
}

// Publish only coordinates in exported files, never server URIs or machine paths.
// LSP and JS both use zero-based UTF-16 columns. Lines in explorer URLs start at 1.
export async function journalIndex(root, files) {
  const { docs, names } = await analyze(root, files)
  const paths = [...docs.keys()]
  const symbols = new Map()
  const result = {}
  for (const [path, doc] of docs) {
    const declarations = new Map()
    symbols.set(path, declarations)
    const defs = [], owners = {}
    for (const { name, nameRange: { start }, kind } of doc.declarations) {
      const line = start.line + 1
      // A type and its constructor can share a name.
      if (!declarations.has(name) || kind !== 'constructor') declarations.set(name, line)
      owners[line] = name
      if (kind === 'def') defs.push([line, start.character, name.length])
    }
    result[path] = { defs, owners, links: [] }
  }
  let recovered = 0
  for (const [path, doc] of docs) {
    const lines = files[path].split('\n')
    const { links } = result[path]
    const imports = new Map()
    lines.forEach((line, i) => {
      const mod = line.match(/^import (\.\S+) as (\w+)/)
      if (!mod) return
      const file = new URL(mod[1], 'https://journal.invalid/' + path).pathname.slice(1)
      if (!docs.has(file)) return
      imports.set(mod[2], file)
      links.push([i + 1, 7, mod[1].length, paths.indexOf(file), 0])
    })
    for (const occurrence of doc.occurrences) {
      const { role, status, target, fullRange: { start, end }, enclosing } = occurrence
      if (role === 'binding' || occurrence.synthetic || start.line !== end.line) continue
      const text = lines[start.line].slice(start.character, end.character)
      const prefix = text.split('.')[0]
      const imported = text.includes('.') && imports.get(prefix)
      const offset = imported ? prefix.length + 1 : 0
      const name = text.slice(offset)
      let file = names.get(target?.uri)
      let line = target ? target.range.start.line + 1 : 0
      if (status === 'unresolved' && occurrence.uncertain) {
        // In recovered BWF markup the LSP can identify a call but lack a target.
        // Only accept explicit imports or declarations in the same module.
        if (!imported && role === 'value' && !/^[A-Z]/.test(name) && lines[start.line][start.character - 1] !== '~') continue
        file = imported || path
        line = symbols.get(file).get(name)
        if (line) recovered++
      }
      if (!file || !line || !name || name === '_' || (file === path && line === start.line + 1)) continue
      // Local parameter bindings can be on the same line as a function name.
      // Keep their forward links without registering them as callers.
      const link = [start.line + 1, start.character + offset, name.length, paths.indexOf(file), line]
      links.push(link)
      if (result[file].owners[line] !== name) continue
      const owner = enclosing?.range.start.line ??
        doc.declarations.findLast(d => d.nameRange.start.line <= start.line)?.nameRange.start.line
      const direct = role === 'call' && !occurrence.inType
      link.push(owner === undefined ? 0 : owner + 1, direct)
    }
  }
  console.log('Journal: bend2-lsp ' + release + ', ' + paths.length + ' files, ' + recovered + ' recovered links')
  return { paths, result }
}
