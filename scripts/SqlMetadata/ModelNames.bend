# Naming rules adapted from inflection 0.5.1. See INFLECTION-LICENSE.
import Base
import ../Tooling/Names.bend as Names
import ./Unicode.bend as Unicode
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

type Ending is Data:
  Ending{suffix: String, keep: Nat, replacement: String}

def inflection_char(+c: Char) -> Char:
  match c:
    case 'İ': 'i'
    case 'ı': 'i'
    case 'ſ': 's'
    case 'K': 'k'
    case _: Char.to_lower(c)

def normalize(value: String) -> String:
  match value:
    case SNil{}: ""
    case SCon{c, rest}: SCon{inflection_char(c), normalize(rest)}

def base_ending(+value: String, length: Nat) -> String:
  String.take(value, Nat.sub(String.length(value), length))

def prefix_before(+original: String, suffix: String) -> String:
  base_ending(original, String.length(suffix))

def uncountable_word(c: Maybe<&2, Char>) -> Bool:
  match c:
    case None{}: True{}
    case Some{head}: Bool.not(Unicode.word(Char.to_u32(head)))

def end_of_word(+normalized: String, +suffix: String) -> Bool:
  Lex.select(Bool, String.ends_with(normalized, suffix),
    _ => uncountable_word(String.get(String.reverse(prefix_before(normalized, suffix)), 0n)),
    _ => False{})

def invariant(+word: String, alternatives: List<&2, String>) -> Bool:
  match alternatives:
    case Nil{}: False{}
    case suffix <> tail: end_of_word(word, suffix) || invariant(word, tail)

def keep_prefix(+source: String, suffix: String, keep: Nat, replacement: String) -> String:
  String.take(source, Nat.add(Nat.sub(String.length(source), String.length(suffix)), keep)) ++ replacement

def choice(+original: String, +lower: String, endings: List<&2, Ending>) -> Maybe<&2, String>:
  match endings:
    case Nil{}: None{}
    case Ending{+suffix, keep, change} <> rest:
      Lex.select(Maybe<&2, String>, String.ends_with(lower, suffix),
        _ => Some{keep_prefix(original, suffix, keep, change)}, _ => choice(original, lower, rest))

def consonant(last: Maybe<&2, Char>, prefix: String) -> Bool:
  match last:
    case None{}: False{}
    case Some{c}: Bool.not(String.contains("aeiouy", Char.show(c))) || String.ends_with(prefix, "qu")

def after_ies(+original: String, +lower: String) -> Maybe<&2, String>:
  +prefix = prefix_before(lower, "ies")
  support = consonant(String.get(String.reverse(prefix), 0n), prefix)
  Text.choose(Maybe<&2, String>, String.ends_with(lower, "ies") && support,
    Some{keep_prefix(original, "ies", 0n, "y")}, None{})

def eligible_ves(last: Maybe<&2, Char>) -> Bool:
  match last:
    case None{}: False{}
    case Some{c}: Bool.not(Char.is_eq(c, 'f'))

def after_ves(+original: String, +lower: String) -> Maybe<&2, String>:
  support = eligible_ves(String.get(String.reverse(prefix_before(lower, "ves")), 0n))
  Text.choose(Maybe<&2, String>, String.ends_with(lower, "ves") && support,
    Some{keep_prefix(original, "ves", 0n, "fe")}, None{})

def endings_after_ves(original: String, lower: String) -> Maybe<&2, String>:
  choice(original, lower, [
    Ending{"thesis", 1n, "hesis"}, Ending{"theses", 1n, "hesis"},
    Ending{"synopsis", 1n, "ynopsis"}, Ending{"synopses", 1n, "ynopsis"},
    Ending{"prognosis", 1n, "rognosis"}, Ending{"prognoses", 1n, "rognosis"},
    Ending{"parenthesis", 1n, "arenthesis"}, Ending{"parentheses", 1n, "arenthesis"},
    Ending{"diagnosis", 1n, "iagnosis"}, Ending{"diagnoses", 1n, "iagnosis"},
    Ending{"basis", 1n, "asis"}, Ending{"bases", 1n, "asis"},
    Ending{"analysis", 1n, "nalysis"}, Ending{"analyses", 1n, "nalysis"},
    Ending{"ta", 1n, "um"}, Ending{"ia", 1n, "um"},
    Ending{"news", 1n, "ews"}, Ending{"ss", 2n, ""}, Ending{"s", 0n, ""}])

def fallback(found: Maybe<&2, String>, next: Unit -> Maybe<&2, String>) -> Maybe<&2, String>:
  match found:
    case Some{value}: Some{value}
    case None{}: next(Unit{})

def remaining(+original: String, +lower: String) -> Maybe<&2, String>:
  fallback(choice(original, lower, [
    Ending{"crisis", 4n, "is"}, Ending{"crises", 4n, "is"},
    Ending{"testis", 4n, "is"}, Ending{"testes", 4n, "is"}, Ending{"shoes", 4n, ""},
    Ending{"oes", 1n, ""}, Ending{"buses", 3n, ""}, Ending{"bus", 3n, ""},
    Ending{"mice", 1n, "ouse"}, Ending{"lice", 1n, "ouse"},
    Ending{"xes", 1n, ""}, Ending{"ches", 2n, ""}, Ending{"sses", 2n, ""}, Ending{"shes", 2n, ""},
    Ending{"movies", 1n, "ovie"}, Ending{"series", 1n, "eries"}]),
    _ => fallback(after_ies(original, lower), _ =>
      fallback(choice(original, lower, [Ending{"lves", 1n, "f"}, Ending{"rves", 1n, "f"},
        Ending{"tives", 4n, ""}, Ending{"hives", 4n, ""}]), _ =>
        fallback(after_ves(original, lower), _ => endings_after_ves(original, lower)))))

def regular(+original: String, +lower: String) -> Maybe<&2, String>:
  Lex.select(Maybe<&2, String>, String.eq(lower, "axis") || String.eq(lower, "axes"),
    _ => Some{String.take(original, 1n) ++ "xis"}, _ => remaining(original, lower))

def first_rules(+original: String, +lower: String) -> Maybe<&2, String>:
  fallback(choice(original, lower, [Ending{"databases", 8n, ""}, Ending{"quizzes", 4n, ""},
    Ending{"matrices", 4n, "ix"}, Ending{"vertices", 4n, "ex"}, Ending{"indices", 3n, "ex"},
    Ending{"passersby", 6n, "by"}]), _ =>
    Lex.select(Maybe<&2, String>, String.starts_with(lower, "oxen"),
      _ => Some{String.take(original, 2n) ++ String.drop(original, 4n)},
      _ => fallback(choice(original, lower, [
        Ending{"aliases", 5n, ""}, Ending{"alias", 5n, ""}, Ending{"statuses", 6n, ""}, Ending{"status", 6n, ""},
        Ending{"octopi", 5n, "us"}, Ending{"octopus", 5n, "us"},
        Ending{"viri", 3n, "us"}, Ending{"virus", 3n, "us"}]), _ => regular(original, lower))))

def cow(+original: String, +lower: String) -> Maybe<&2, String>:
  +word = String.reverse(String.take(String.reverse(original), 4n))
  +ascii = String.eq(String.to_lower(word), "kine")
  +change = Text.choose(String, String.starts_with(word, "K"), "Cow", "cow")
  Text.choose(Maybe<&2, String>, String.ends_with(lower, "kine") && ascii,
    Some{prefix_before(original, "kine") ++ change}, None{})

def inflect(+original: String, +lower: String) -> String:
  Text.value_or(fallback(choice(original, lower, [Ending{"zombies", 1n, "ombie"}]), _ =>
    fallback(cow(original, lower), _ =>
      fallback(choice(original, lower, [
        Ending{"moves", 1n, "ove"}, Ending{"sexes", 1n, "ex"}, Ending{"children", 1n, "hild"},
        Ending{"humans", 1n, "uman"}, Ending{"men", 1n, "an"}, Ending{"people", 1n, "erson"}]),
        _ => first_rules(original, lower)))), original)

def singular(+name: String) -> String:
  +lower = normalize(name)
  Lex.select(String, invariant(lower, ["equipment", "fish", "information", "jeans", "money", "rice", "series", "sheep", "species"]),
    _ => name, _ => Lex.select(String, String.ends_with(name, "\n"),
      _ => inflect(base_ending(name, 1n), base_ending(lower, 1n)) ++ "\n",
      _ => inflect(name, lower)))

def upper(character: Char) -> String:
  Unicode.upper(Char.to_u32(character))

def camel_tail(text: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{'_', SCon{'\n', tail}}: "_\n" ++ camel_tail(tail)
    case SCon{'_', SCon{letter, tail}}: upper(letter) ++ camel_tail(tail)
    case SCon{letter, tail}: SCon{letter, camel_tail(tail)}

def camel(text: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{'\n', tail}: SCon{'\n', camel_tail(tail)}
    case SCon{c, tail}: upper(c) ++ camel_tail(tail)

def name(+schema: String, +table: String) -> String:
  +one = singular(table)
  prefix = Text.choose(String, String.eq(schema, "public"), "", camel(schema))
  Names.type_name(prefix ++ camel(Text.choose(String, String.is_empty(one), table, one)))
