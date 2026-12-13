// Ordered lexical rules for the languages used in the guide's code samples.
const strings = /"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'/
const number = /\b\d+(?:\.\d+)?n?\b/
const key = /[\w./-]+(?=\s*:)/
const parameter = /\$\{[^}\n]+\}/
const bend = {
  string: /"""|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'/,
  comment: /#[^\n]*/,
  keyword: /\b(?:import|as|def|type|is|do|return|case|match|sql|for|law)\b/,
  type: /\b[A-Z][\w]*\b/,
  function: /\b[a-z_][\w]*(?=\s*\()/,
  number,
  operator: /<-|->|=>/,
}
const javascript = {
  comment: /\/\/[^\n]*/,
  string: strings,
  keyword: /\b(?:import|from|as|export|const|let|if|return|function|await|new|true|false|null|undefined)\b/,
  function: /\b[\w$]+(?=\s*\()/,
  number,
  operator: /=>|===|!==|\?\?|\?\.|&&|\|\|/,
}
const languages = {
  bend: {
    tag: /<\/?[a-z][\w-]*(?=[\s/>])/,
    attribute: /\b[\w:-]+(?=\s*=)/,
    ...bend,
  },
  js: javascript,
  html: {
    comment: /<!--[\s\S]*?-->/,
    string: strings,
    tag: /<\/?[A-Za-z][\w:-]*|\/?>/,
    attribute: /\b[\w:-]+(?=\s*=)/,
  },
  jsx: {
    tag: /<\/?(?:[A-Za-z][\w.-]*(?=[\s/>])|(?=>))/,
    ...javascript,
  },
  sql: {
    comment: /--[^\n]*/,
    parameter,
    string: strings,
    keyword: /\b(?:SELECT|FROM|WHERE|AS|AND|OR|CREATE|TABLE|GENERATED|ALWAYS|IDENTITY|PRIMARY|KEY|NOT|NULL|ORDER|BY|DESC|LIMIT|OFFSET|INSERT|INTO|VALUES|ON|CONFLICT|DO|NOTHING|UPDATE|SET|DELETE|RETURNING|EXISTS|JOIN|LEFT|WITH|GROUP|ALTER|REFERENCES|DEFAULT|UNIQUE|CASCADE|INDEX)\b/i,
    type: /\b(?:bigint|text|regclass|uuid|timestamptz|integer|boolean)\b/i,
    number,
  },
  shell: {
    comment: /(?:^|(?<=\s))#[^\n]*/,
    function: /^[\w./-]+/m,
    string: strings,
    parameter: /\$[\w]+/,
    option: /(?:^|(?<=\s))--?[\w-]+/,
    url: /https?:\/\/[^\s]+/,
  },
  json: {
    attribute: /"(?:\\.|[^"\\])*"(?=\s*:)/,
    string: strings,
    number,
  },
  yaml: { attribute: key, string: strings, number },
  css: {
    attribute: key,
    number: /#[a-f\d]{3,8}\b/i,
    tag: /[\w.-]+(?=\s*\{)/,
  },
  url: {
    url: /https?:\/\/[^/\s]+/,
    attribute: /[\w-]+(?==)/,
    string: /(?<==)[^&\s]+/,
  },
}

const patterns = new Map()
for (const [language, rules] of Object.entries(languages)) {
  const pattern = Object.entries(rules).map(([kind, rule]) => `(?<${kind}>${rule.source})`).join('|')
  patterns.set(language, new RegExp(pattern, language === 'sql' || language === 'css' ? 'gim' : 'gm'))
}

// Keep code as text nodes, including markup examples displayed in HTML chapters.
export function tokenize(source, language, fragment) {
  const regex = patterns.get(language)
  if (!regex) {
    fragment.append(source)
    return
  }
  let end = 0
  for (const match of source.matchAll(regex)) {
    if (end < match.index) fragment.append(source.slice(end, match.index))
    const token = document.createElement('span')
    const kind = Object.keys(match.groups).find(key => match.groups[key] !== undefined)
    token.className = 'syntax-' + kind
    token.textContent = match[0]
    fragment.append(token)
    end = match.index + match[0].length
  }
  if (end < source.length) fragment.append(source.slice(end))
}

function exampleLanguage(code) {
  if (code.dataset.language) return code.dataset.language
  const source = code.textContent.trimStart()
  if (/^(import Base|def |type )/.test(source)) return 'bend'
  if (/^(SELECT|CREATE TABLE|ALTER TABLE|INSERT INTO)\b/.test(source)) return 'sql'
  if (/^(mkdir|git |curl |npm |python3? |scripts\/|\.\/|cd )/.test(source)) return 'shell'
  if (/^<[a-z]/.test(source)) return 'bend'
  if (/^(document\.|const |let )/.test(source)) return 'js'
}

export function highlightExamples(root) {
  for (const code of root.querySelectorAll('pre code')) {
    const fragment = document.createDocumentFragment()
    const language = exampleLanguage(code)
    if (!languages[language] && language !== 'typedsql') continue
    if (language === 'typedsql') {
      const parts = code.textContent.split('"""')
      parts.forEach((part, i) => {
        if (i) tokenize('"""', 'bend', fragment)
        tokenize(part, i % 2 ? 'sql' : 'bend', fragment)
      })
    } else {
      tokenize(code.textContent, language, fragment)
    }
    code.replaceChildren(fragment)
  }
}
