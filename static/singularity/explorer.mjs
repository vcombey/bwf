import { tokenize } from '../guide-syntax.mjs'
import { explanation, tour } from './journal-notes.mjs'

function element(tag, text, className) {
  const node = document.createElement(tag)
  if (text) node.textContent = text
  if (className) node.className = className
  return node
}

function link(label, path, line, className) {
  const node = element('a', label, className)
  node.href = '#code/' + encodeURI(path) + ':' + line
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
    index.set(path, { source, lines, modules, symbols })
  }
  return index
}

function renderSource(index, path, notes) {
  const { lines, modules } = index.get(path)
  const language = path.endsWith('.mjs') ? 'js' : path.split('.').pop()
  const fragment = document.createDocumentFragment()
  let sql = false
  lines.forEach((line, i) => {
    const row = element('span', '', 'source-row')
    const number = link(i + 1, path, i + 1, 'source-number')
    number.tabIndex = -1
    const note = explanation(path, line)
    if (note) {
      notes.set(i + 1, note)
      row.classList.add('explained')
      number.setAttribute('aria-label', 'Line ' + (i + 1) + ', ' + note[0])
    }
    const content = element('span', '', 'source-text')
    const mod = line.match(/^import (\.\S+) as (\w+)/)
    if (mod && modules.has(mod[2])) {
      tokenize('import ', 'bend', content)
      content.append(link(mod[1], modules.get(mod[2]), 1))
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
    const entry = link(name, path, 1)
    entry.dataset.path = path
    parent.append(entry)
  }
  return root
}

function explore(root, files, signal) {
  const get = selector => root.querySelector(selector)
  const index = sourceIndex(files)
  const pre = get('pre'), code = get('code'), tree = get('.source-tree')
  const search = get('input'), toggle = get('.source-toggle')
  const note = get('.source-note'), tabs = get('.source-tours')
  const folders = fileTree(index)
  const notes = new Map()
  let path, selected, explained
  tabs.replaceChildren()
  for (const [label, file, pattern] of tour) {
    const at = index.get(file)?.lines.findIndex(line => pattern.test(line))
    if (at >= 0) tabs.append(link(label, file, at + 1))
  }

  function showFiles(open) {
    toggle.setAttribute('aria-expanded', String(open))
    root.classList.toggle('files-open', open)
    if (open) search.focus()
  }

  function filter() {
    const term = search.value.trim().toLowerCase()
    if (!term) {
      tree.replaceChildren(folders)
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
      if (file.toLowerCase().includes(term)) matches.append(link(file, file, 1))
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

  function explain(n) {
    if (n === explained) return
    explained = n
    const [title, text] = notes.get(n) ?? ['Explore the source', 'Select a line number, then use Link to copy its address. Copy saves the entire file to your clipboard.']
    note.querySelector('strong').textContent = n ? title + ' · L' + n : title
    note.querySelector('p').textContent = text
    note.querySelectorAll('button').forEach(button => { button.hidden = notes.size < 2 })
    code.querySelector('.reading')?.classList.remove('reading')
    if (n) code.children[n - 1].classList.add('reading')
  }

  function navigate() {
    const match = location.hash.match(/^#code\/(.+):(\d+)$/)
    let next
    try { if (match) next = decodeURI(match[1]) } catch { /* Ignore an invalid link. */ }
    let line = Number(match?.[2])
    if (!index.has(next)) {
      if (path && location.hash !== '#code') return
      next = tour[0][1]
      line = index.get(next).lines.findIndex(s => tour[0][2].test(s)) + 1
    }
    selected = Math.min(Math.max(line, 1), index.get(next).lines.length)
    if (path !== next) {
      path = next
      notes.clear()
      explained = undefined
      get('.source-path').textContent = path
      get('.source-path').title = path
      code.replaceChildren(renderSource(index, path, notes))
    }
    showFiles(false)
    search.value = ''
    filter()
    code.querySelector('.selected')?.classList.remove('selected')
    const row = code.children[selected - 1]
    for (const tab of tabs.children) {
      if (tab.hash === row.firstChild.hash) {
        tab.setAttribute('aria-current', 'true')
        tabs.scrollLeft = tab.offsetLeft - tabs.offsetLeft - (tabs.clientWidth - tab.offsetWidth) / 2
      } else tab.removeAttribute('aria-current')
    }
    if (!tabs.querySelector('[aria-current]')) tabs.scrollLeft = 0
    row.classList.add('selected')
    pre.scrollLeft = 0
    pre.scrollTop = row.offsetTop - pre.clientHeight * .23
    explain(notes.has(selected) ? selected : 0)
  }

  toggle.onclick = () => showFiles(!root.classList.contains('files-open'))
  search.oninput = filter
  search.onkeydown = event => {
    if (event.key === 'Enter') tree.querySelector('a')?.click()
    if (event.key === 'Escape') {
      search.value = ''
      filter()
      showFiles(false)
      toggle.focus()
    }
  }
  root.onclick = event => {
    if (event.target.closest('a')?.hash === location.hash) navigate()
  }
  function inspect(event) {
    const row = event.target.closest('.explained')
    if (row) explain(Number(row.firstChild.textContent))
  }
  code.onmouseover = inspect
  code.onfocusin = inspect
  code.onclick = inspect
  note.querySelectorAll('button').forEach((button, i) => {
    button.onclick = () => {
      const numbers = [...notes.keys()]
      const at = explained || selected
      const n = i ? numbers.find(n => n > at) ?? numbers[0] : numbers.findLast(n => n < at) ?? numbers.at(-1)
      code.children[n - 1].firstChild.click()
    }
  })
  get('.source-wrap').onclick = event => {
    event.currentTarget.setAttribute('aria-pressed', String(pre.classList.toggle('wrapped')))
    pre.scrollTop = code.children[selected - 1].offsetTop - pre.clientHeight * .23
  }
  for (const [selector, value] of [
    ['.source-copy', () => index.get(path).source],
    ['.source-link', () => code.children[selected - 1].firstChild.href],
  ]) {
    const button = get(selector), label = button.textContent
    button.title = selector === '.source-copy' ? 'Copy file' : 'Copy link to selected line'
    let timer
    button.onclick = async () => {
      try {
        await navigator.clipboard.writeText(value())
        button.textContent = 'Copied'
      } catch { button.textContent = 'Blocked' }
      clearTimeout(timer)
      timer = setTimeout(() => { button.textContent = label }, 1500)
    }
  }
  window.addEventListener('hashchange', navigate, { signal })
  navigate()
  if (location.hash.startsWith('#code/')) root.closest('section').scrollIntoView()
}

export function mountExplorer(signal) {
  const root = document.querySelector('#code .source-browser')
  if (!root) return
  async function load() {
    try {
      const response = await fetch(new URL('./journal.json', import.meta.url), { signal })
      if (!response.ok) throw new Error('Journal source unavailable')
      const files = await response.json()
      if (!signal.aborted) explore(root, files, signal)
    } catch (error) {
      if (signal.aborted) return
      console.error(error)
      root.querySelector('code').textContent = 'Could not load Journal. Download the source above.'
    }
  }
  if (location.hash.startsWith('#code') || !window.IntersectionObserver) return load()
  // A pasted line link can change only the hash while the hero is still visible.
  function start() {
    observer.disconnect()
    window.removeEventListener('hashchange', checkHash)
    load()
  }
  function checkHash() {
    if (location.hash.startsWith('#code/')) start()
  }
  const observer = new IntersectionObserver(entries => {
    if (entries.some(entry => entry.isIntersecting)) start()
  })
  window.addEventListener('hashchange', checkHash, { signal })
  observer.observe(root)
  signal.addEventListener('abort', () => observer.disconnect(), { once: true })
}
