import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { supplemental: { 'plurals-type-cardinal': cardinals } } =
  require('cldr-core/supplemental/plurals.json');
const { supplemental: { numberingSystems } } =
  require('cldr-core/supplemental/numberingSystems.json');
const { supplemental: { parentLocales: { parentLocale } } } =
  require('cldr-core/supplemental/parentLocales.json');

export const categories = ['zero', 'one', 'two', 'few', 'many', 'other'];

function* localeParents(locale) {
  for (let tag = locale; tag; tag = parentLocale[tag] ?? tag.slice(0, Math.max(tag.lastIndexOf('-'), 0))) {
    yield tag;
  }
}

function relation(source) {
  const match = /^([nivwftce])(?: % (\d+))? (!?=) ([\d.,]+)$/.exec(source);
  if (!match) throw new Error('Unsupported CLDR plural relation ' + source);
  const [, operand, modulus, operator, values] = match;
  // Exact integers have no fractional digits or compact exponent.
  const usesCount = operand === 'n' || operand === 'i';
  const term = modulus ? 'Nat.mod(count, ' + modulus + 'n)' : 'count';
  if (!usesCount) {
    const includesZero = values.split(',').some(range => range.split('..')[0] === '0');
    return includesZero === (operator === '=') ? 'True{}' : 'False{}';
  }
  const ranges = values.split(',').map(range => {
    const [low, high] = range.split('..');
    return high
      ? '(Nat.is_ge(' + term + ', ' + low + 'n) && Nat.is_le(' + term + ', ' + high + 'n))'
      : 'Nat.is_eq(' + term + ', ' + low + 'n)';
  }).join(' || ');
  return operator === '!=' ? 'Bool.not(' + ranges + ')' : '(' + ranges + ')';
}

export function cardinalRules(locale) {
  for (const tag of localeParents(locale)) {
    if (!Object.hasOwn(cardinals, tag)) continue;
    return Object.entries(cardinals[tag]).flatMap(([key, rule]) => {
      const condition = rule.split('@')[0].trim();
      if (!condition) return [];
      return [[key.slice('pluralRule-count-'.length), condition
        .split(' or ')
        .map(clause => '(' + clause.split(' and ').map(relation).join(' && ') + ')')
        .join(' || ')]];
    });
  }
  throw new Error('No CLDR cardinal rules for ' + locale);
}

export function integerFormat(locale) {
  for (const tag of localeParents(locale)) {
    let content;
    try {
      content = readFileSync(require.resolve('cldr-numbers-full/main/' + tag + '/numbers.json'), 'utf8');
    } catch (error) {
      if (error.code !== 'MODULE_NOT_FOUND') throw error;
      continue;
    }
    const numbers = JSON.parse(content).main[tag].numbers;
    const system = numbers.defaultNumberingSystem;
    const digits = numberingSystems[system]?._digits;
    const symbols = numbers['symbols-numberSystem-' + system];
    const pattern = numbers['decimalFormats-numberSystem-' + system]?.standard;
    // The default decimal pattern determines grouping. Integer formatting rounds
    // to zero fractional digits and keeps the decimal pattern's sign.
    const parsed = /^(#*(?:,#+)*0)(?:\.#+)?$/.exec(pattern ?? '');
    if (!digits || Array.from(digits).length !== 10 || !symbols || !parsed) {
      throw new Error('Unsupported CLDR default integer format for ' + tag);
    }
    const widths = parsed[1].split(',').reverse().map(group => group.length);
    const primary = widths.length > 1 ? widths[0] : 0;
    const secondary = widths.length > 2 ? widths[1] : primary;
    return {
      digits, separator: symbols.group,
      primary, secondary, minDigits: primary + Number(numbers.minimumGroupingDigits),
    };
  }
  throw new Error('No CLDR number data for ' + locale);
}
