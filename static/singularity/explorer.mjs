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

function sourceIndex(files) {
  const index = new Map()
  for (const [path, source] of Object.entries(files)) {
    const lines = source.replace(/\n$/, '').split('\n')
    const modules = new Map(), symbols = new Map()
    lines.forEach((line, i) => {
      const mod = line.match(/^import (\.\S+) as (\w+)/)
      if (mod) {
        const target = new URL(mod[1], 'https://journal.invalid/' + path).pathname.slice(1)
        if (Object.hasOwn(files, target)) modules.set(mod[2], target)
      }
      const name = line.match(/^(?:def|type|law) ([\w.]+)/)
      if (name) symbols.set(name[1], i + 1)
    })
    index.set(path, { lines, modules, symbols })
  }
  return index
}

function renderSource(index, path) {
  const { lines, modules } = index.get(path)
  const language = path.endsWith('.mjs') ? 'js' : path.split('.').pop()
  const fragment = document.createDocumentFragment()
  let sql = false
  lines.forEach((line, i) => {
    const row = element('span', '', 'source-row')
    const number = link(i + 1, path, i + 1, 'source-number')
    number.tabIndex = -1
    const content = element('span', '', 'source-text')
    const mod = line.match(/^import (\.\S+) as (\w+)/)
    if (mod && modules.has(mod[2])) {
      tokenize('import ', 'bend', content)
      content.append(link(mod[1], modules.get(mod[2])))
      tokenize(' as ' + mod[2], 'bend', content)
    } else if (language === 'bend') {
      for (const part of line.split(/(""")/)) {
        if (part === '"""') sql = !sql
        tokenize(part, sql && part !== '"""' ? 'sql' : 'bend', content)
      }
      // Only link qualified names whose module and declaration both exist.
      for (const token of content.querySelectorAll('.syntax-function, .syntax-type')) {
        const dot = token.previousSibling
        if (dot?.textContent !== '.') continue
        const target = modules.get(dot.previousSibling?.textContent)
        const at = index.get(target)?.symbols.get(token.textContent)
        if (at) {
          const jump = link(token.textContent, target, at, token.className)
          jump.title = 'Go to ' + target + ':' + at
          token.replaceWith(jump)
        }
      }
    } else tokenize(line, language, content)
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
      code.replaceChildren(renderSource(index, path))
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
