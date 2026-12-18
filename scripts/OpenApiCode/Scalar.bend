import Base
import ./Refined.bend as Refined
import ./Domain.bend as D
import ./Schema.bend as Schema
import ./Routes.bend as Routes
import ../Tooling/Document.bend as Doc
import ../Tooling/Names.bend as Names
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json
import ../../libs/openapi/Url.bend as Url

def keywords(kind: D.ScalarKind) -> List<&2, String>:
  match kind:
    case D.NumberKind{}: ["format"]
    case D.TextKind{}: ["format", "x-bwf-validate-format", "enum", "minLength", "maxLength", "pattern", "not"]
    case D.IntKind{}: ["minimum", "maximum", "format", "enum"]
    case D.BoolKind{}: ["enum"]
    case _: []

def unknown(xs: Doc.Fields, +allowed: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}: []
    case (+name, _) <> rest:
      +tail = unknown(rest, allowed)
      Text.choose(List<&2, String>, D.includes(allowed, name) || String.eq(name, "type"), tail, name <> tail)

def validate(spec: Json.Json, kind: String, name: String) -> Result<&2, &2, String, Unit>:
  match spec:
    case Json.Obj{fields}:
      +extra = unknown(fields, keywords(D.classify(kind)))
      D.result(Unit, List.is_empty(&2, String, extra), Unit{}, name ++ ": unsupported URL schema keywords " ++ String.join(extra, ", "))
    case _: Fail{name ++ ": unsupported URL schema"}

def strip_zeros(text: String) -> String:
  match text:
    case SCon{'0', tail}: strip_zeros(tail)
    case _: text

def integer(+text: String, sign: String) -> String:
  +digits = strip_zeros(text)
  Lex.select(String, String.is_empty(text) || Bool.not(Url.integer_digits(text)), _ => "", _ =>
    Text.choose(String, String.is_empty(digits), "0", sign ++ digits))

def canonical(text: String) -> String:
  match text:
    case SCon{'-', tail}: integer(tail, "-")
    case _: integer(text, "")

def literal(value: Json.Json, kind: String) -> Maybe<&2, String>:
  match value:
    case Json.Number{+n}: Text.choose(Maybe<&2, String>, String.eq(kind, "integer") && Url.integer(n), Some{n}, None{})
    case Json.Str{s}: Text.choose(Maybe<&2, String>, String.eq(kind, "string"), Some{s}, None{})
    case Json.Boolean{b}: Text.choose(Maybe<&2, String>, String.eq(kind, "boolean"), Some{Url.boolean(b)}, None{})
    case _: None{}

def required(value: Maybe<&2, String>, error: String) -> Result<&2, &2, String, String>:
  match value:
    case Some{s}: Done{s}
    case None{}: Fail{error}

def as_strings(items: List<&2, Json.Json>, +kind: String, +name: String, +seen: List<&2, String>) -> Result<&2, &2, String, List<&2, String>>:
  match items:
    case Nil{}: Done{List.reverse(&2, String, seen)}
    case value <> rest:
      do Result<&2, &2, String, List<&2, String>>:
        +wire : String <- required(literal(value, kind), name ++ ": unsupported enum value type")
        _ : Unit <- D.result(Unit, Bool.not(D.includes(seen, wire)), Unit{}, name ++ ": duplicate enum value")
        as_strings(rest, kind, name, wire <> seen)

def values(value: Maybe<&2, Json.Json>, kind: String, name: String) -> Result<&2, &2, String, List<&2, String>>:
  match value:
    case None{}: Done{[]}
    case Some{Json.Arr{Nil{}}}: Fail{name ++ ": unsupported enum value type"}
    case Some{Json.Arr{items}}: as_strings(items, kind, name, [])
    case _: Fail{name ++ ": unsupported enum value type"}

def fit(kind: String, +base: String, +rules: List<&2, D.Rule>, +text: String) -> Bool:
  match kind:
    case "integer":
      +n = canonical(text)
      Bool.not(String.is_empty(n)) && (Bool.not(String.eq(base, "U32")) || (Url.integer_le("0", n) && Url.integer_le(n, "4294967295"))) &&
        D.accepted(rules, n)
    case "boolean": String.eq(text, "true") || String.eq(text, "false")
    case _: D.accepted(rules, text)

def filter(enum: List<&2, String>, +kind: String, +base: String, +rules: List<&2, D.Rule>) -> List<&2, String>:
  match enum:
    case Nil{}: []
    case +text <> rest:
      +tail = filter(rest, kind, base, rules)
      Text.choose(List<&2, String>, fit(kind, base, rules, text), text <> tail, tail)

def usable(+rules: List<&2, D.Rule>, +enum: List<&2, String>, +text: String) -> Bool:
  D.accepted(rules, text) && (List.is_empty(&2, String, enum) || D.includes(enum, text))

def restricted_segment(+rules: List<&2, D.Rule>, +enum: List<&2, String>) -> Bool:
  usable(rules, enum, "") || usable(rules, enum, ".") || usable(rules, enum, "..")

def json_strings(items: List<&2, String>) -> List<&2, Json.Json>:
  match items:
    case Nil{}: []
    case s <> rest: Json.Str{s} <> json_strings(rest)

def codec(name: String, encode: String, decode: String) -> Json.Json:
  Json.Arr{[Json.Str{name}, Json.Str{encode}, Json.Str{decode}]}

def length_hint(rules: List<&2,D.Rule>) -> String:
  match rules:
    case Nil{}: ""
    case D.MinLength{n} <> rest: ", at least " ++ n ++ " characters" ++ length_hint(rest)
    case D.MaxLength{n} <> rest: ", at most " ++ n ++ " characters" ++ length_hint(rest)
    case _ <> rest: length_hint(rest)

# Text already has an identity encoder. Other scalar parameters must retain
# the Bend type expected by the PostgreSQL codec.
def sql_body(kind: String, base: String, start: String, body: String) -> String:
  match kind base:
    case "string" _: ""
    case "integer" "U32": start ++ "Sql.Integer" ++ body ++ "Sql.Integer{U32.show(value)}"
    case "integer" _: start ++ "Sql.Integer" ++ body ++ "Sql.Integer{value}"
    case "number" _: start ++ "Sql.Decimal" ++ body ++ "Sql.Decimal{value}"
    case "boolean" _: start ++ "Bool" ++ body ++ "value"
    case _ _: ""

def sql_parameter(+name: String, kind: String, base: String) -> String:
  +start = "\n\ndef to_sql_" ++ name ++ "(v: " ++ name ++ ") -> "
  +body = ":\n  " ++ name ++ "{value, _} = v\n  "
  sql_body(kind,base,start,body)

def definition(+name: String, +base: String, encode: String, decode: String, +checks: List<&2, String>, hint: String, +sql_kind: String) -> String:
  condition = Text.choose(String, List.is_empty(&2, String, checks), "True{}", String.join(checks, " && "))
  # PostgreSQL sends integer cells as text, including values refined to U32.
  from_sql = Text.choose(String, String.eq(base,"U32"), "decode_", "make_")
  Schema.refinement(name, base, "value", condition, "Invalid " ++ name ++ hint, "value") ++
    "\n\ndef encode_" ++ name ++ "(v: " ++ name ++ ") -> String:\n  " ++ name ++ "{value, _} = v\n  " ++ encode ++ "(value)" ++
    "\n\ndef decode_" ++ name ++ "(s: String) -> " ++ Routes.result(name) ++ ":\n  do " ++ Routes.result(name) ++
    ":\n    value : " ++ base ++ " <- " ++ decode ++ "(s)\n    make_" ++ name ++ "(value)" ++
    Text.choose(String, Bool.not(String.is_empty(sql_kind)),
      "\n\ndef from_sql_" ++ sql_kind ++ "_" ++ name ++ "(value: String) -> " ++ Routes.result(name) ++ ":\n  " ++ from_sql ++ name ++ "(value)", "")

# The generated name also keys the registry that detects conflicting component definitions.
def generate(+name: String, named: Bool, +kind: String, +base: String, +encoder: String, +decoder: String,
             +enum: List<&2, String>, +rules: List<&2, D.Rule>, +shared: Bool) -> Result<&2, &2, String, Json.Json>:
  +custom = named || Bool.not(List.is_empty(&2, D.Rule, rules) && List.is_empty(&2, String, enum))
  +checks = D.checks(rules)
  +bounded = String.eq(kind,"string") && Refined.bounded(rules)
  +operands = Lex.select(List<&2,String>,bounded,_ => Refined.checks(rules),_ => checks)
  +allowed = filter(enum, kind, base, rules)
  item = Lex.select(Json.Json, List.is_empty(&2, String, enum),
    _ => Json.Str{definition(name, base, encoder, decoder, operands, length_hint(rules),
      Text.choose(String,shared,"",Text.choose(String,String.eq(kind,"string"),"text",Text.choose(String,String.eq(kind,"integer"),"integer","")))) ++
      Text.choose(String,shared,"",sql_parameter(name,kind,base)) ++ Lex.select(String,bounded,_ => Refined.source(name,rules),_ => "")},
    _ => Json.Arr{json_strings(allowed)})
  Lex.select(Result<&2, &2, String, Json.Json>, custom,
    _ => D.result(Json.Json, List.is_empty(&2, String, enum) || Bool.not(List.is_empty(&2, String, allowed)),
      Json.Arr{[codec(name, "encode_" ++ name, "decode_" ++ name), Json.Arr{json_strings(checks)}, item]}, name ++ ": empty enum after applying constraints"),
    _ => Done{Json.Arr{[codec(base, encoder, decoder), Json.Null{}, Json.Null{}]}})

def compile(g: D.Grammar, +name: String, +suggested: String, +named: Bool, +kind: String,
            +enum: List<&2, String>, segment: Bool, header: Bool, shared: Bool) -> Result<&2, &2, String, Json.Json>:
  D.Grammar{+base, encoder, decoder, +rules} = g
  +h = header && String.eq(kind, "string")
  +s = segment && String.eq(kind, "string") && restricted_segment(rules, enum)
  +tag = Text.choose(String, h, suggested ++ "Value", name) ++ Text.choose(String, s, "Segment", "")
  +policy = List.concat(&2, D.Rule, [rules, Text.choose(List<&2, D.Rule>, h, [D.Header{}], []),
    Text.choose(List<&2, D.Rule>, s, [D.Segment{}], [])])
  Lex.select(Result<&2, &2, String, Json.Json>, s && Bool.not(List.is_empty(&2, String, enum)),
    _ => Fail{name ++ ": enum includes a value that cannot be an HTTP path segment"},
    _ => generate(tag, named, kind, base, encoder, decoder, enum, policy, shared))

def build(+spec: Json.Json, +component: String, +suggested: String, segment: Bool, header: Bool, shared: Bool) -> Result<&2, &2, String, Json.Json>:
  +kind = Doc.text(Doc.get(spec, "type"))
  +named = Bool.not(String.is_empty(component))
  +name = Text.choose(String, named, Names.type_name(component), suggested)
  do Result<&2, &2, String, Json.Json>:
    _ : Unit <- D.result(Unit, named || Names.simple_identifier(suggested), Unit{}, "Expected a Bend identifier")
    +g : D.Grammar <- D.grammar(D.classify(kind), spec, name)
    _ : Unit <- validate(spec, kind, name)
    enum : List<&2, String> <- values(Json.field(spec, "enum"), kind, name)
    compile(g, name, suggested, named, kind, enum, segment, header, shared)

def witness(g: D.Grammar, +kind: String, +enum: List<&2, String>, +text: String) -> Bool:
  D.Grammar{base, _, _, rules} = g
  +value = Text.choose(String, String.eq(kind, "integer"), canonical(text), text)
  fit(kind, base, rules, text) && (List.is_empty(&2, String, enum) || D.includes(enum, value))

def accepts(+spec: Json.Json, text: String) -> Result<&2, &2, String, Json.Json>:
  +kind = Doc.text(Doc.get(spec, "type"))
  do Result<&2, &2, String, Json.Json>:
    g : D.Grammar <- D.grammar(D.classify(kind), spec, "path")
    enum : List<&2, String> <- values(Json.field(spec, "enum"), kind, "path")
    return Json.Boolean{witness(g, kind, enum, text)}
