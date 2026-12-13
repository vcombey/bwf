import { readFileSync } from 'node:fs';
import { parseTree, printParseErrorCode } from 'jsonc-parser';
import { parseMessage, validate } from 'messageformat';
import { cardinalRules, categories, integerFormat } from './cldr.mjs';

const types = new Map([['string', 'String'], ['integer', 'Nat']]);
const identifier = /^[a-z][a-z0-9_]*$/;
const reserved = new Set(['locale_code', 'locale_from_code', 'default_locale', 'translate', 'message_code']);
const utf8 = new TextDecoder('utf-8', { fatal: true });

function literal(value) {
  if (/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uD800-\uDFFF]/u.test(value)) {
    throw new Error('Unsupported control character or unpaired surrogate');
  }
  return JSON.stringify(value);
}

function fields(node, label) {
  if (node?.type !== 'object') throw new Error(label + ': expected an object');
  const result = new Map();
  for (const { children: [key, value] } of node.children) {
    if (result.has(key.value)) throw new Error(label + ': duplicate key ' + key.value);
    result.set(key.value, value);
  }
  return result;
}

function readMessage(node) {
  if (node.type !== 'string') throw new Error('Expected a MessageFormat 2 string');
  const model = parseMessage(node.value);
  validate(model);
  const inputs = new Map();
  for (const { name, type, value } of model.declarations) {
    const annotation = value.functionRef;
    if (type !== 'input' || !annotation || !types.has(annotation.name) || annotation.options || value.attributes) {
      throw new Error('Expected .input {$' + name + ' :string} or .input {$' + name + ' :integer} without options');
    }
    if (!identifier.test(name)) throw new Error('Invalid Bend parameter name $' + name);
    inputs.set(name, annotation.name);
  }
  return { model, inputs };
}

function checkContract(reference, translations) {
  for (const [key, { inputs }] of reference) {
    if (!translations.has(key)) throw new Error(key + ': missing message');
    const translated = translations.get(key).inputs;
    for (const [name, type] of inputs) {
      if (!translated.has(name)) throw new Error(key + ': missing input $' + name);
      if (translated.get(name) !== type) throw new Error(key + ': $' + name + ' must remain :' + type);
    }
    for (const name of translated.keys()) {
      if (!inputs.has(name)) throw new Error(key + ': unexpected input $' + name);
    }
  }
  for (const key of translations.keys()) {
    if (!reference.has(key)) throw new Error(key + ': unexpected message');
  }
}

function readCatalog(source) {
  const errors = [];
  const document = parseTree(source, errors, { disallowComments: true });
  if (errors.length) {
    const { error, offset } = errors[0];
    const lines = source.slice(0, offset).split('\n');
    throw new Error('line ' + lines.length + ', column ' + (lines.at(-1).length + 1) + ': ' + printParseErrorCode(error));
  }

  const root = fields(document, 'Catalog');
  const defaultCode = root.get('default')?.value;
  if (root.size !== 2 || typeof defaultCode !== 'string') {
    throw new Error('Expected a default locale and a locales object');
  }
  const seen = new Set();
  const locales = [...fields(root.get('locales'), 'locales')].sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0).map(([code, node]) => {
    if (new Intl.Locale(code).baseName !== code) throw new Error('Expected a canonical locale tag without extensions: ' + code);
    const id = code.split('-').map(part => part[0].toUpperCase() + part.slice(1)).join('_');
    if (seen.has(id)) throw new Error('Duplicate Bend locale constructor for ' + code);
    seen.add(id);
    const messages = new Map();
    for (const [key, message] of fields(node, code)) {
      try {
        if (!identifier.test(key) || reserved.has(key) || key.startsWith('mf2_')) {
          throw new Error('Expected an available lower-case Bend function name');
        }
        messages.set(key, readMessage(message));
      } catch (error) {
        throw new Error(code + ': ' + key + ': ' + error.message);
      }
    }
    return { code, id, messages };
  });
  const reference = locales.find(locale => locale.code === defaultCode);
  if (!reference || !reference.messages.size) throw new Error('Expected a nonempty reference locale ' + defaultCode);
  for (const locale of locales) {
    try {
      checkContract(reference.messages, locale.messages);
    } catch (error) {
      throw new Error(locale.code + ': ' + error.message);
    }
  }
  return { reference, locales };
}

function emitPattern(pattern, inputs, locale) {
  const parts = pattern.map(part => {
    if (typeof part === 'string') return literal(part);
    if (part.type !== 'expression' || part.arg?.type !== 'variable' || part.attributes) {
      throw new Error('Expected plain text or a reference to a declared input');
    }

    const name = part.arg.name;
    const type = inputs.get(name);
    if (!type) throw new Error('Undeclared input $' + name);
    if (part.functionRef && (part.functionRef.name !== type || part.functionRef.options)) {
      throw new Error('$' + name + ' must use its declared formatter :' + type + ' without options');
    }
    if (type === 'string') return 'arg_' + name;
    locale.format = true;
    return 'mf2_format_' + locale.id.toLowerCase() + '(arg_' + name + ')';
  });
  return parts.join(' ++ ') || '""';
}

function emitBody({ model, inputs }, locale, indent) {
  if (model.type === 'message') return [indent + emitPattern(model.pattern, inputs, locale)];
  if (model.selectors.length !== 1 || inputs.get(model.selectors[0].name) !== 'integer') {
    throw new Error('Expected a single .match selector declared as :integer');
  }
  const argument = 'arg_' + model.selectors[0].name;
  const exact = [];
  const plurals = [];
  let fallback;
  for (const { keys: [key], value } of model.variants) {
    const result = emitPattern(value, inputs, locale);
    if (key.type === '*') fallback = result;
    else if (/^(0|[1-9][0-9]*)$/.test(key.value)) exact.push([key.value, result]);
    else if (categories.includes(key.value)) plurals.push([key.value, result]);
    else throw new Error('Unsupported non-natural integer match key ' + key.value);
  }
  const lines = [];
  if (plurals.length) {
    locale.plural = true;
    lines.push(indent + '+mf2_category = mf2_cardinal_' + locale.id.toLowerCase() + '(' + argument + ')');
  }
  const conditions = [
    ...exact.map(([number, result]) => ['Nat.is_eq(' + argument + ', ' + number + 'n)', result]),
    ...plurals.map(([category, result]) => ['String.eq(mf2_category, ' + literal(category) + ')', result]),
  ];
  return [...lines, indent + choices(conditions, fallback)];
}

function choices(conditions, fallback) {
  return conditions.reduceRight((next, [condition, result]) =>
    'mf2_choose(' + condition + ', _ => ' + result + ', _ => ' + next + ')', fallback);
}

const formatting = String.raw`
def mf2_digits(text: String, +digits: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{digit, rest}:
      offset = U32.to_nat(U32.sub(Char.to_u32(digit), 48))
      String.take(String.drop(digits, offset), 1n) ++ mf2_digits(rest, digits)

def mf2_groups(text: String, +separator: String, +width: Nat, +remaining: Nat) -> String:
  match text remaining:
    case SNil{} _: ""
    case SCon{digit, SNil{}} _: SCon{digit, ""}
    case SCon{digit, rest} 1n: SCon{digit, separator ++ mf2_groups(rest, separator, width, width)}
    case SCon{digit, rest} n: SCon{digit, mf2_groups(rest, separator, width, Nat.sub(n, 1n))}

def mf2_group(+text: String, separator: String, first: Nat, width: Nat, minimum: Nat) -> String:
  mf2_choose(Nat.is_lt(String.length(text), minimum), _ => text,
    _ => String.reverse(mf2_groups(String.reverse(text), String.reverse(separator), width, first)))
`;

function localeHelpers(locale) {
  const lines = [];
  if (locale.format) {
    const fmt = integerFormat(locale.code);
    const digits = 'mf2_digits(Nat.show(count), ' + literal(fmt.digits) + ')';
    const expression = fmt.primary === 0 ? digits :
      'mf2_group(' + [digits, literal(fmt.separator), fmt.primary + 'n', fmt.secondary + 'n', fmt.minDigits + 'n'].join(', ') + ')';
    lines.push('def mf2_format_' + locale.id.toLowerCase() + '(count: Nat) -> String:', '  ' + expression, '');
  }
  if (locale.plural) {
    const rules = cardinalRules(locale.code).map(([category, condition]) => [condition, literal(category)]);
    lines.push('def mf2_cardinal_' + locale.id.toLowerCase() + '(+count: Nat) -> String:',
      '  ' + choices(rules, '"other"'), '');
  }
  return lines;
}

function emitCatalog({ reference, locales }) {
  const functions = [];
  const variants = [], render = [], codes = [];
  const names = new Set(locales.map(locale => locale.id));
  for (const [key, { inputs }] of reference.messages) {
    const args = [...inputs].sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0)
      .map(([name, type]) => '+arg_' + name + ': ' + types.get(type));
    let name = key.replace(/(^|_)([a-z])/g, (_, prefix, letter) => letter.toUpperCase());
    // A catalog key can have the same spelling as a locale, e.g. en.
    while (names.has(name)) name = 'Message_' + name;
    names.add(name);
    const params = args.map(arg => arg.split(':')[0].slice(1));
    variants.push('  ' + name + '{' + args.map(arg => arg.slice(1)).join(', ') + '}');
    render.push('    case ' + name + '{' + params.join(', ') + '}: ' + key + '(' + ['locale', ...params].join(', ') + ')');
    codes.push('    case ' + name + '{' + params.map(() => '_').join(', ') + '}: ' + literal(key));
    functions.push('def ' + key + '(' + ['locale: Locale', ...args].join(', ') + ') -> String:', '  match locale:');
    for (const locale of locales) {
      try {
        functions.push('    case ' + locale.id + '{}:', ...emitBody(locale.messages.get(key), locale, '      '));
      } catch (error) {
        throw new Error(locale.code + ': ' + key + ': ' + error.message);
      }
    }
    functions.push('');
  }

  return [
    'import Base', '',
    'type Locale is Data:',
    ...locales.map(locale => '  ' + locale.id + '{}'), '',
    'def default_locale() -> Locale:',
    '  ' + reference.id + '{}', '',
    'def locale_code(locale: Locale) -> String:',
    '  match locale:',
    ...locales.map(locale => '    case ' + locale.id + '{}: ' + literal(locale.code)), '',
    'def mf2_known_locale(code: String) -> Maybe<&2, Locale>:',
    '  match code:',
    ...locales.map(locale => '    case ' + literal(locale.code.toLowerCase()) + ': Some{' + locale.id + '{}}'),
    '    case _: None{}', '',
    'def locale_from_code(code: String) -> Maybe<&2, Locale>:',
    '  mf2_known_locale(String.to_lower(code))', '',
    'def mf2_choose(flag: Bool, yes: Unit -> String, no: Unit -> String) -> String:',
    '  match flag:',
    '    case True{}: yes(Unit{})',
    '    case False{}: no(Unit{})', '',
    ...(locales.some(locale => locale.format) ? [formatting] : []),
    ...locales.flatMap(localeHelpers), ...functions,
    'type Message is Data:', ...variants, '',
    'def translate(locale: Locale, message: Message) -> String:', '  match message:', ...render, '',
    'def message_code(message: Message) -> String:', '  match message:', ...codes, '',
  ].join('\n');
}

try {
  const source = utf8.decode(readFileSync(0));
  process.stdout.write(emitCatalog(readCatalog(source)));
} catch (error) {
  console.error((process.argv[2] ?? '<catalog>') + ': ' + error.message);
  process.exitCode = 1;
}
