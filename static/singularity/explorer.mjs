import { tokenize } from '../guide-syntax.mjs'

function element(tag, text, className) {
  const node = document.createElement(tag)
  if (text) node.textContent = text
  if (className) node.className = className
  return node
}

function link(label, path, line, className) {
  const node = element('a', label, className)
  node.href = '#' + encodeURI(path) + (line ? ':' + line : '')
  return node
}

// Collect declarations before resolving uses, including forward references.
function sourceIndex(files) {
  const index = new Map()
  for (const [path, source] of Object.entries(files)) {
    const lines = source.replace(/\n$/, '').split('\n')
    const modules = new Map(), symbols = new Map(), tokens = []
    index.set(path, { lines, tokens, symbols })
    if (!path.endsWith('.bend')) continue
    let sql = false, owner, parameters = new Set()
    lines.forEach((line, i) => {
      const mod = line.match(/^import (\.\S+) as (\w+)/)
      if (mod) {
        const target = new URL(mod[1], 'https://journal.invalid/' + path).pathname.slice(1)
        if (Object.hasOwn(files, target)) modules.set(mod[2], target)
        tokens[i] = [{ start: 7, name: mod[1], target: modules.has(mod[2]) && { path: target } }]
        return
      }
      const declaration = !sql && line.match(/^(def|type|law) ([\w.]+)/)
      if (declaration) {
        owner = declaration[2]
        parameters = new Set(Array.from(line.matchAll(/\b(\w+)\s*:(?!:)/g), match => match[1]))
      }
      const constructor = !sql && line.match(/^  ((?:\w+\.)*[A-Z]\w*)\{/)
      const declared = declaration?.[2] ?? (constructor && symbols.get(owner)?.kind === 'type' ? constructor[1] : null)
      const parts = tokens[i] = []
      // Ignore quoted text, comments and embedded SQL, even when they contain call syntax.
      for (const match of line.matchAll(/"""|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|#.*|\b[A-Za-z_]\w*(?:\.\w+)*/g)) {
        const [name] = match, start = match.index
        if (name === '"""') {
          sql = !sql
          parts.push({ start, name, sql })
          continue
        }
        if (sql || !/^\w/.test(name)) continue
        if (name === declared && start === (declaration ? declaration[1].length + 1 : 2)) {
          const symbol = { path, line: i + 1, kind: declaration?.[1], uses: [] }
          if (!symbols.has(name)) symbols.set(name, symbol)
          if (symbol.kind === 'def') parts.push({ start, name, symbol })
          continue
        }
        const dot = name.indexOf('.')
        const qualified = dot >= 0 && modules.has(name.slice(0, dot))
        const offset = qualified ? dot + 1 : 0
        const member = name.slice(offset)
        if (!qualified && !/(?:^|\.)[A-Z]/.test(member)) {
          const after = line.slice(start + name.length).trimStart()
          // Bend also passes functions as values, e.g. Url.required(T, decode_T, ...).
          if (parameters.has(member) || !(line[start - 1] === '~' || /^[(),]/.test(after))) continue
        }
        parts.push({ start: start + offset, name: member, owner,
          file: qualified ? modules.get(name.slice(0, dot)) : path })
      }
    })
  }
  for (const [path, { tokens }] of index) {
    tokens.forEach((parts, i) => {
      for (const part of parts) {
        if (!part.file) continue
        const target = index.get(part.file).symbols?.get(part.name)
        if (!target) continue
        part.target = target
        const last = target.uses.at(-1)
        if (target.kind === 'def' && (last?.path !== path || last.line !== i + 1)) {
          target.uses.push({ path, line: i + 1, owner: part.owner })
        }
      }
    })
  }
  return index
}

function callerButton(name, uses, menu) {
  const button = element('button', name, 'source-callers')
  button.title = 'Show ' + uses.length + ' references to ' + name
  button.popoverTargetElement = menu
  button.onclick = () => {
    menu.replaceChildren(element('strong', uses.length + ' references to ' + name))
    for (const use of uses) {
      const entry = link('', use.path, use.line)
      entry.append(element('span', use.owner))
      entry.append(element('small', use.path + ':' + use.line))
      menu.append(entry)
    }
    const rect = button.getBoundingClientRect()
    const below = innerHeight - rect.bottom
    const above = below < 220 && rect.top > below
    menu.style.maxHeight = Math.min(340, (above ? rect.top : below) - 16) + 'px'
    menu.style.top = above ? 'auto' : rect.bottom + 4 + 'px'
    menu.style.bottom = above ? innerHeight - rect.top + 4 + 'px' : 'auto'
    menu.style.left = Math.max(8, Math.min(rect.left, innerWidth - 396)) + 'px'
  }
  return button
}

function renderSource(index, path, menu) {
  const { lines, tokens } = index.get(path)
  const language = path.endsWith('.mjs') ? 'js' : path.split('.').pop()
  const fragment = document.createDocumentFragment()
  let sql = false
  lines.forEach((line, i) => {
    const row = element('span', '', 'source-row')
    const number = link(i + 1, path, i + 1, 'source-number')
    number.tabIndex = -1
    const content = element('span', '', 'source-text')
    let end = 0
    for (const part of tokens[i] ?? []) {
      const { start, name, symbol, target } = part
      const uses = symbol?.uses
      if (!target && !uses?.length && part.sql === undefined) continue
      tokenize(line.slice(end, start), sql ? 'sql' : language, content)
      end = start + name.length
      if (part.sql !== undefined) {
        sql = part.sql
        tokenize(name, 'bend', content)
        continue
      }
      const dest = target || uses[0]
      const jump = uses?.length > 1 ? callerButton(name, uses, menu) : link(name, dest.path, dest.line)
      if (!jump.title) jump.title = (uses ? 'Go to reference in ' : 'Go to ') + dest.path + (dest.line ? ':' + dest.line : '')
      if (dest.line) jump.classList.add(/(?:^|\.)[A-Z]\w*$/.test(name) ? 'syntax-type' : 'syntax-function')
      content.append(jump)
    }
    tokenize(line.slice(end), sql ? 'sql' : language, content)
    // Keep leading spaces with the first token when a long expression wraps.
    if (content.firstChild?.nodeType === Node.TEXT_NODE && /^\s+$/.test(content.firstChild.data)) {
      content.firstChild.replaceWith(element('span', content.firstChild.data, 'source-indent'))
    }
    row.append(number, content)
    fragment.append(row)
  })
  return fragment
}

function fileTree(index) {
  const root = element('div')
  const folders = new Map([['', root]])
  for (const path of index.keys()) {
    const parts = path.split('/')
    const name = parts.pop()
    let parent = root, prefix = ''
    for (const part of parts) {
      prefix += part + '/'
      if (!folders.has(prefix)) {
        const group = element('details')
        const heading = element('summary', part)
        if (prefix === 'Gen/') heading.append(element('small', 'Generated'))
        group.append(heading)
        parent.append(group)
        folders.set(prefix, group)
      }
      parent = folders.get(prefix)
    }
    const entry = link(name, path)
    entry.dataset.path = path
    parent.append(entry)
  }
  return root
}

function explore(files) {
  const index = sourceIndex(files)
  const pre = document.querySelector('pre')
  const code = pre.querySelector('code')
  const tree = document.querySelector('.source-tree')
  const search = document.querySelector('input')
  const menu = element('nav', '', 'source-references')
  menu.popover = 'auto'
  menu.setAttribute('aria-label', 'References')
  menu.onclick = event => {
    const entry = event.target.closest('a')
    if (entry) {
      menu.hidePopover()
      if (entry.hash === location.hash) navigate()
    }
  }
  document.body.append(menu)
  const folders = fileTree(index)
  let path

  function filter() {
    const term = search.value.trim().toLowerCase()
    if (!term) {
      if (tree.firstChild !== folders) tree.replaceChildren(folders)
      const active = folders.querySelector('[aria-current]')
      if (active) active.removeAttribute('aria-current')
      const file = folders.querySelector('[data-path="' + CSS.escape(path) + '"]')
      for (let dir = file.parentElement; dir !== folders; dir = dir.parentElement) dir.open = true
      file.setAttribute('aria-current', 'true')
      const offset = file.offsetTop - tree.scrollTop
      if (offset < 0 || offset + file.offsetHeight > tree.clientHeight) tree.scrollTop = file.offsetTop - tree.clientHeight / 2
      return
    }
    const matches = element('div', '', 'source-results')
    for (const file of index.keys()) {
      if (file.toLowerCase().includes(term)) matches.append(link(file, file))
    }
    const hits = []
    for (const [file, { lines }] of index) {
      lines.forEach((line, i) => {
        const at = line.toLowerCase().indexOf(term)
        if (at < 0) return
        const start = Math.max(0, at - 18)
        const label = 'L' + (i + 1) + '  ' + line.slice(start, start + 100).trim()
        hits.push({ file, n: i + 1, label, definition: /^(def|law|type) /.test(line) && at < 12 })
      })
    }
    hits.sort((a, b) => b.definition - a.definition)
    for (const { file, n, label } of hits.slice(0, 100)) {
      const result = link(file, file, n)
      result.append(element('small', label))
      matches.append(result)
    }
    if (hits.length > 100) matches.append(element('p', 'Showing 100 of ' + hits.length + ' hits. Refine your search.'))
    if (!matches.childElementCount) matches.append(element('p', 'No matching files.'))
    tree.replaceChildren(matches)
    tree.scrollTop = 0
  }

  function navigate() {
    menu.hidePopover()
    const match = location.hash.match(/^#(.+?)(?::(\d+))?$/)
    let file
    try { if (match) file = decodeURI(match[1]) } catch { /* Invalid fragment. */ }
    if (file === 'routes/Feed.bend' && index.has('components/Feed.bend')) {
      file = 'components/Feed.bend'
      history.replaceState(history.state, '', '#' + file + (match[2] ? ':' + match[2] : ''))
    }
    const showFile = index.has(file)
    document.body.classList.toggle('view-file', showFile)
    if (!showFile) file = file === 'files' && path ? path : 'main.bend'
    if (path !== file) {
      path = file
      document.title = path + ' · Journal · BWF'
      pre.setAttribute('aria-label', path)
      code.replaceChildren(renderSource(index, path, menu))
    }
    search.value = ''
    filter()
    code.querySelector('.selected')?.classList.remove('selected')
    const row = showFile && code.children[Number(match[2]) - 1]
    if (row) row.classList.add('selected')
    pre.scrollTop = row ? row.offsetTop - pre.clientHeight * .25 : 0
  }

  search.oninput = filter
  search.onkeydown = event => {
    if (event.key === 'Enter') tree.querySelector('a')?.click()
    if (event.key === 'Escape') {
      search.value = ''
      filter()
    }
  }
  tree.onclick = event => {
    const link = event.target.closest('a')
    if (link && link.hash === location.hash) navigate()
  }
  document.querySelector('.source-toggle').onclick = () => { location.hash = 'files' }
  window.addEventListener('hashchange', navigate)
  navigate()
}

try {
  const response = await fetch(new URL('./journal.json', import.meta.url))
  if (!response.ok) throw new Error('Journal source unavailable')
  explore(await response.json())
} catch (error) {
  console.error(error)
  document.querySelector('.source-tree').textContent = 'Could not load Journal.'
  document.body.classList.remove('view-file')
}
