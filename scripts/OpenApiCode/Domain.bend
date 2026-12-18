import Base
import ../../libs/openapi/Formats.bend as Formats
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json
import ../../libs/openapi/Url.bend as Url

type Bounds is Data:
  Bounds{low: String, high: String}

def result(-A: Data, valid: Bool, value: A, error: String) -> Result<&2, &2, String, A>:
  match valid:
    case True{}: Done{value}
    case False{}: Fail{error}

def includes(names: List<&2, String>, key: String) -> Bool:
  List.contains(~String, ~String.eq, names, key)

def limit(value: Maybe<&2, Json.Json>, key: String) -> Result<&2, &2, String, String>:
  match value:
    case None{}: Done{""}
    case Some{Json.Number{+n}}: result(String, Url.integer(n), n, "Expected integer " ++ key)
    case _: Fail{"Expected integer " ++ key}

def preset(+name: String) -> Result<&2, &2, String, Bounds>:
  Lex.select(Result<&2, &2, String, Bounds>, String.eq(name, "int64"), _ => Done{Bounds{"-9223372036854775808", "9223372036854775807"}}, _ =>
    Lex.select(Result<&2, &2, String, Bounds>, String.eq(name, "int32"), _ => Done{Bounds{"-2147483648", "2147483647"}}, _ =>
      Lex.select(Result<&2, &2, String, Bounds>, String.eq(name, "uint32"), _ => Done{Bounds{"0", "4294967295"}}, _ =>
        result(Bounds, String.eq(name, "unix-time"), Bounds{"", ""}, "Unsupported integer format " ++ name))))

def format(spec: Json.Json) -> Result<&2, &2, String, Bounds>:
  match spec:
    case Json.Null{}: Done{Bounds{"", ""}}
    case Json.Str{name}: preset(name)
    case _: Fail{"Unsupported integer format"}

def boundary(+first: String, +second: String, maximum: Bool) -> String:
  match first second:
    case SNil{} _: second
    case _ SNil{}: first
    case _ _: Text.choose(String, U32.is_eq(Bool.to_u32(Url.integer_le(first, second)), Bool.to_u32(maximum)), second, first)

def intersect(bounds: Bounds, low: String, high: String) -> Result<&2, &2, String, Bounds>:
  Bounds{a, b} = bounds
  +lo = boundary(a, low, True{})
  +hi = boundary(b, high, False{})
  result(Bounds, String.is_empty(lo) || String.is_empty(hi) || Url.integer_le(lo, hi), Bounds{lo, hi}, "Empty integer interval")

def bounds(+spec: Json.Json) -> Result<&2, &2, String, Bounds>:
  do Result<&2, &2, String, Bounds>:
    preset : Bounds <- format(Doc.get(spec, "format"))
    low : String <- limit(Json.field(spec, "minimum"), "minimum")
    high : String <- limit(Json.field(spec, "maximum"), "maximum")
    intersect(preset, low, high)

type Pattern is Data:
  Slug{}
  NonSpace{}
  Literal{function: String, needle: String}

def plain(text: String) -> Bool:
  match text:
    case SNil{}: True{}
    case SCon{c, rest}: Bool.not(String.contains(".*+?^${}()[]\\|", Char.show(c))) && plain(rest)

def literal_pattern(+text: String) -> Result<&2, &2, String, Pattern>:
  +start = String.starts_with(text, "^")
  +end = String.ends_with(text, "$")
  +body = String.drop(text, U32.to_nat(Bool.to_u32(start)))
  +needle = String.take(body, Nat.sub(String.length(body), U32.to_nat(Bool.to_u32(end))))
  fn = Text.choose(String, start, Text.choose(String, end, "eq", "starts_with"), Text.choose(String, end, "ends_with", "contains"))
  result(Pattern, plain(needle), Literal{fn, needle}, "unsupported pattern " ++ text)


def pattern(+text: String) -> Result<&2, &2, String, Pattern>:
  Lex.select(Result<&2, &2, String, Pattern>, String.eq(text, "^[a-z0-9]+(-[a-z0-9]+)*$"),
    _ => Done{Slug{}}, _ => Lex.select(Result<&2, &2, String, Pattern>, String.eq(text, "[^ ]"),
      _ => Done{NonSpace{}}, _ => literal_pattern(text)))

def expression(p: Pattern) -> String:
  match p:
    case NonSpace{}: "Bool.not(String.is_empty(String.join(String.split(value, ' '), \"\")))"
    case Slug{}: "Url.slug_chars(value, False{})"
    case Literal{fn, needle}: "String." ++ fn ++ "(value, " ++ String.quote(needle) ++ ")"

def matches(p: Pattern, value: String) -> Bool:
  match p:
    case NonSpace{}: Bool.not(String.is_empty(String.join(String.split(value, ' '), "")))
    case Slug{}: Url.slug_chars(value, False{})
    case Literal{"eq", needle}: String.eq(value, needle)
    case Literal{"starts_with", needle}: String.starts_with(value, needle)
    case Literal{"ends_with", needle}: String.ends_with(value, needle)
    case Literal{_, needle}: String.contains(value, needle)

def string_list(xs: List<&2, Json.Json>) -> Bool:
  match xs:
    case Nil{}: True{}
    case Json.Str{_} <> rest: string_list(rest)
    case _: False{}

def excluded_strings(fields: Doc.Fields) -> Result<&2, &2, String, List<&2, String>>:
  match fields:
    case ("const", Json.Str{s}) <> Nil{}: Done{[s]}
    case ("enum", Json.Arr{+xs}) <> Nil{}:
      result(List<&2, String>, string_list(xs), Doc.strings(xs), "Only a string const or string enum exclusion is supported")
    case _: Fail{"Only a string const or string enum exclusion is supported"}

def exclusion_fields(kind: Json.Json, fields: Doc.Fields) -> Result<&2, &2, String, List<&2, String>>:
  match kind:
    case Json.Str{"string"}: excluded_strings(Doc.without(fields, "type"))
    case _: excluded_strings(fields)

def exclusions(value: Maybe<&2, Json.Json>) -> Result<&2, &2, String, List<&2, String>>:
  match value:
    case None{}: Done{[]}
    case Some{Json.Obj{+fields}}:
      exclusion_fields(Doc.get(Json.Obj{fields}, "type"), fields)
    case _: Fail{"Only a string const or string enum exclusion is supported"}

type Rule is Data:
  Integer{}
  Lower{n: String, u32: Bool}
  Upper{n: String, u32: Bool}
  Number{}
  MinLength{n: String}
  MaxLength{n: String}
  Match{pattern: Pattern}
  Exclude{value: String}
  Format{name: String}
  Header{}
  Segment{}

def emit(rule: Rule) -> String:
  match rule:
    case Integer{}: "Url.integer(value)"
    case Lower{n, True{}}: "U32.is_ge(value, " ++ n ++ ")"
    case Lower{n, False{}}: "Url.integer_le(" ++ String.quote(n) ++ ", value)"
    case Upper{n, True{}}: "U32.is_le(value, " ++ n ++ ")"
    case Upper{n, False{}}: "Url.integer_le(value, " ++ String.quote(n) ++ ")"
    case Number{}: "Json.number_valid(value, 0)"
    case MinLength{n}: "Nat.is_ge(String.length(value), " ++ n ++ "n)"
    case MaxLength{n}: "Nat.is_le(String.length(value), " ++ n ++ "n)"
    case Match{p}: expression(p)
    case Exclude{v}: "Bool.not(String.eq(value, " ++ String.quote(v) ++ "))"
    case Format{name}: "bwf_format(" ++ String.quote(name) ++ ", value)"
    case Header{}: "Url.header_value(value)"
    case Segment{}: "Url.usable_segment(value)"

def accepts(rule: Rule, +text: String) -> Bool:
  match rule:
    case Integer{}: Url.integer(text)
    case Lower{n, _}: Url.integer_le(n, text)
    case Upper{n, _}: Url.integer_le(text, n)
    case Number{}: Json.number_valid(text, 0)
    case MinLength{n}: Url.integer_le(n, Nat.show(String.length(text)))
    case MaxLength{n}: Url.integer_le(Nat.show(String.length(text)), n)
    case Match{p}: matches(p, text)
    case Exclude{v}: Bool.not(String.eq(text, v))
    case Format{name}: Formats.bwf_format(name, text)
    case Header{}: Url.header_value(text)
    case Segment{}: Url.usable_segment(text)

def accepted(rules: List<&2, Rule>, +text: String) -> Bool:
  match rules:
    case Nil{}: True{}
    case r <> rest: accepts(r, text) && accepted(rest, text)

def checks(rules: List<&2, Rule>) -> List<&2, String>:
  match rules:
    case Nil{}: []
    case r <> rest: emit(r) <> checks(rest)

def length(value: Maybe<&2, Json.Json>, +minimum: Bool, name: String) -> Result<&2, &2, String, List<&2, Rule>>:
  match value:
    case None{}: Done{[]}
    case Some{Json.Number{+n}}:
      result(List<&2, Rule>, Url.magnitude(n), [Text.choose(Rule, minimum, MinLength{n}, MaxLength{n})],
        name ++ ": invalid " ++ Text.choose(String, minimum, "minLength", "maxLength"))
    case _: Fail{name ++ ": invalid " ++ Text.choose(String, minimum, "minLength", "maxLength")}

def pattern_rule(value: Maybe<&2, Json.Json>) -> Result<&2, &2, String, List<&2, Rule>>:
  match value:
    case None{}: Done{[]}
    case Some{Json.Str{s}}:
      do Result<&2, &2, String, List<&2, Rule>>:
        p : Pattern <- pattern(s)
        return [Match{p}]
    case _: Fail{"unsupported pattern"}

def forbidden(items: List<&2, String>) -> List<&2, Rule>:
  match items:
    case Nil{}: []
    case x <> rest: Exclude{x} <> forbidden(rest)

def valid_format(format: Json.Json, allowed: List<&2, String>) -> Bool:
  match format:
    case Json.Null{}: True{}
    case Json.Str{value}: includes(allowed, value)
    case _: False{}

def asserted_format(enabled: Maybe<&2, Json.Json>, +format: String, name: String) -> Result<&2, &2, String, List<&2, Rule>>:
  match enabled:
    case None{}: Done{[]}
    case Some{Json.Boolean{False{}}}: Done{[]}
    case Some{Json.Boolean{True{}}}:
      result(List<&2, Rule>, includes(["uuid","email","ipv4","date","time","date-time"], format),
        [Format{format}], name ++ ": unsupported asserted format " ++ format)
    case _: Fail{name ++ ": expected boolean x-bwf-validate-format"}

def string_rules(+spec: Json.Json, +name: String) -> Result<&2, &2, String, List<&2, Rule>>:
  do Result<&2, &2, String, List<&2, Rule>>:
    _ : Unit <- result(Unit, valid_format(Doc.get(spec, "format"),
      ["uri", "uri-reference", "email", "uuid", "date-time", "date", "hostname", "ipv4", "ipv6", "password", "time",
       "duration", "uri-template", "regex", "currency", "decimal"]), Unit{}, name ++ ": unsupported string format")
    min : List<&2, Rule> <- length(Json.field(spec, "minLength"), True{}, name)
    max : List<&2, Rule> <- length(Json.field(spec, "maxLength"), False{}, name)
    patterns : List<&2, Rule> <- pattern_rule(Json.field(spec, "pattern"))
    excluded : List<&2, String> <- exclusions(Json.field(spec, "not"))
    asserted : List<&2, Rule> <- asserted_format(Json.field(spec, "x-bwf-validate-format"), Doc.text(Doc.get(spec, "format")), name)
    return List.concat(&2, Rule, [min, max, patterns, forbidden(excluded), asserted])

type Grammar is Data:
  Grammar{base: String, encoder: String, decoder: String, rules: List<&2, Rule>}

def unsigned_range(+lo: String, +hi: String) -> Bool:
  Bool.not(String.is_empty(lo) || String.is_empty(hi)) && Url.integer_le("0", lo) && Url.integer_le(hi, "4294967295")

def numeric(bounds: Bounds) -> Grammar:
  Bounds{+low, +high} = bounds
  +unsigned = unsigned_range(low, high)
  +upper = Text.choose(List<&2, Rule>, String.is_empty(high) || (unsigned && String.eq(high, "4294967295")), [], [Upper{high, unsigned}])
  +limits = Text.choose(List<&2, Rule>, String.is_empty(low) || (unsigned && String.eq(low, "0")), upper, Lower{low, unsigned} <> upper)
  Text.choose(Grammar, unsigned, Grammar{"U32", "U32.show", "Url.parse_u32", limits},
    Grammar{"String", "Url.string", "Url.parse_string", Integer{} <> limits})

type ScalarKind is Data:
  IntKind{}
  NumberKind{}
  TextKind{}
  BoolKind{}
  Unknown{value: String}

def classify(+name: String) -> ScalarKind:
  Text.choose(ScalarKind, String.eq(name, "string"), TextKind{},
    Text.choose(ScalarKind, String.eq(name, "integer"), IntKind{},
      Text.choose(ScalarKind, String.eq(name, "number"), NumberKind{},
        Text.choose(ScalarKind, String.eq(name, "boolean"), BoolKind{}, Unknown{name}))))

def grammar(kind: ScalarKind, +spec: Json.Json, +name: String) -> Result<&2, &2, String, Grammar>:
  match kind:
    case IntKind{}:
      do Result<&2, &2, String, Grammar>:
        range : Bounds <- bounds(spec)
        return numeric(range)
    case NumberKind{}: result(Grammar, valid_format(Doc.get(spec, "format"), ["double", "float"]),
      Grammar{"String", "Url.string", "Url.parse_string", [Number{}]}, name ++ ": unsupported number format")
    case TextKind{}:
      do Result<&2, &2, String, Grammar>:
        rules : List<&2, Rule> <- string_rules(spec, name)
        return Grammar{"String", "Url.string", "Url.parse_string", rules}
    case BoolKind{}: Done{Grammar{"Bool", "Url.boolean", "Url.parse_bool", []}}
    case Unknown{value}: Fail{name ++ ": unsupported URL type " ++ value}
