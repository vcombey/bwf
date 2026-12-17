import Base
import ../SqlSyntax/Declarations.bend as D
import ../Tooling/Document.bend as Doc
import ../Tooling/Names.bend as Names
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def required_elements(kind: String) -> Bool:
  +compact = String.join(String.split(kind, ' '), "")
  +list = Text.choose(String, String.starts_with(compact, "Maybe<&2,"), String.drop(compact, 9n), compact)
  String.starts_with(list, "List<&2,") && Bool.not(String.starts_with(list, "List<&2,Maybe<"))

def find(+source: String, name: String) -> Json.Json:
  D.record_with_types(Lex.Cursor{source, 0n}, name, True{})

@unsafe
def fields(items: List<&2, Json.Json>, +source: String, +qualifier: String, +path: String,
           +parents: List<&2, String>, +openapi: Bool) -> List<&2, Json.Json>:
  match items:
    case Nil{}: []
    case Json.Arr{Json.Str{label} <> Json.Str{kind} <> Nil{}} <> rest:
      child(kind, source, qualifier, path ++ label, parents, openapi) <> fields(rest, source, qualifier, path, parents, openapi)
    case _ <> rest: fields(rest, source, qualifier, path, parents, openapi)

@unsafe
def expand(record: Json.Json, source: String, +qualifier: String, path: String,
           parents: List<&2, String>, openapi: Bool) -> Json.Json:
  match record:
    case Json.Arr{Json.Str{ctor} <> Json.Arr{members} <> Nil{}}:
      Json.Arr{[Json.Str{qualifier ++ ctor}, Json.Arr{fields(members, source, qualifier, path, parents, openapi)}]}
    case _: Json.Null{}

def leaf(label: String, decoder: String, items: Bool) -> Json.Json:
  Json.Arr{[Json.Str{label}, Json.Str{decoder}, Json.Boolean{items}]}

@unsafe
def child(+kind: String, +source: String, +qualifier: String, +path: String,
          +parents: List<&2, String>, +openapi: Bool) -> Json.Json:
  +adapter = Text.choose(String,String.contains(source,"\ndef from_sql_text_" ++ kind ++ "("),"from_sql_text_","from_sql_integer_") ++ kind
  Lex.select(Json.Json, openapi && Names.simple_identifier(kind) && String.contains(source,"\ndef db_cell_" ++ kind ++ "("),
    _ => leaf(path,"",False{}),_ =>
  Lex.select(Json.Json, openapi && Names.simple_identifier(kind) && String.contains(source, "\ndef " ++ adapter ++ "("),
    _ => leaf(path, qualifier ++ adapter, False{}), _ =>
    Lex.select(Json.Json, Names.simple_identifier(kind) &&
      Bool.not(Names.base_name(kind) || List.contains(~String, ~String.eq, parents, kind)),
      _ => nested(find(source, kind), kind, source, qualifier, path, parents, openapi),
      _ => leaf(path, "", required_elements(kind)))))

def nested(record: Json.Json, +kind: String, +source: String, +qualifier: String, +path: String,
           parents: List<&2, String>, openapi: Bool) -> Json.Json:
  match record:
    case Json.Null{}: leaf(path, "", required_elements(kind))
    case _: expand(record, source, qualifier, path ++ ".", kind <> parents, openapi)

def masked(+source: String, +member: String, qualifier: String, openapi: Bool) -> Json.Json:
  expand(find(source, member), source, qualifier, "", [member], openapi)

def local(source: String, +member: String, qualifier: String, openapi: Bool) -> Json.Json:
  masked(D.mask(Lex.Cursor{source, 0n}), member, qualifier, openapi)

def paths(items: List<&2, Json.Json>) -> List<&2, String>:
  match items:
    case Nil{}: []
    case Json.Str{label} <> rest: label <> paths(rest)
    case Json.Arr{Json.Str{label} <> _ <> _ <> Nil{}} <> rest: label <> paths(rest)
    case Json.Arr{_ <> Json.Arr{members} <> Nil{}} <> rest: List.append(&2, String, paths(members), paths(rest))
    case _ <> rest: paths(rest)

def conversions(items: List<&2, Json.Json>) -> List<&2, Text.Field>:
  match items:
    case Nil{}: []
    case Json.Arr{Json.Str{label} <> Json.Str{SNil{}} <> Json.Boolean{True{}} <> Nil{}} <> rest:
      Text.Field{label,"array"} <> conversions(rest)
    case Json.Arr{_ <> Json.Str{SNil{}} <> _ <> Nil{}} <> rest: conversions(rest)
    case Json.Arr{Json.Str{label} <> Json.Str{fn} <> _ <> Nil{}} <> rest:
      Text.Field{label,Text.choose(String,String.contains(fn,"from_sql_text_"),"text","integer")} <> conversions(rest)
    case Json.Arr{_ <> Json.Arr{members} <> Nil{}} <> rest:
      List.append(&2, Text.Field, conversions(members), conversions(rest))
    case _ <> rest: conversions(rest)

def variables(labels: List<&2, String>, +index: Nat) -> List<&2, Text.Field>:
  match labels:
    case Nil{}: []
    case label <> rest: Text.Field{label, "field_" ++ Nat.show(index)} <> variables(rest, 1n+index)

def variable(field: Text.Field) -> String:
  Text.Field{_, name} = field
  name

type Conversion is Data:
  Conversion{decode: String, input: String}

type Assembly is Data:
  Assembly{values: List<&2, String>, checks: List<&2, Conversion>}

def combine(value: String, check: List<&2, Conversion>, rest: Assembly) -> Assembly:
  Assembly{values, checks} = rest
  Assembly{value <> values, List.append(&2, Conversion, check, checks)}

def pick(variables: List<&2, Text.Field>, label: String) -> String:
  Text.value_or(Text.lookup(variables, label), "")

def converted(fn: String, +v: String, rest: Assembly) -> Assembly:
  match fn:
    case SNil{}: combine(v, [], rest)
    case _: combine(v ++ "_decoded", [Conversion{fn, v}], rest)

def constructed(ctor: String, items: List<&2, String>) -> String:
  ctor ++ "{" ++ String.join(items, ", ") ++ "}"

def group(ctor: String, body: Assembly, rest: Assembly) -> Assembly:
  Assembly{values, checks} = body
  combine(constructed(ctor, values), checks, rest)

def assemble(items: List<&2, Json.Json>, +vars: List<&2, Text.Field>) -> Assembly:
  match items:
    case Nil{}: Assembly{[], []}
    case Json.Str{label} <> more: combine(pick(vars, label), [], assemble(more, vars))
    case Json.Arr{Json.Str{label} <> Json.Str{fn} <> _ <> Nil{}} <> more:
      converted(fn, pick(vars, label), assemble(more, vars))
    case Json.Arr{Json.Str{ctor} <> Json.Arr{members} <> Nil{}} <> more:
      group(ctor, assemble(members, vars), assemble(more, vars))
    case _ <> more: assemble(more, vars)

def adapted_name(+name: String) -> String:
  String.drop(name,String.length(Text.choose(String,String.starts_with(name,"from_sql_text_"),"from_sql_text_","from_sql_integer_")))

def qualified_type(parts: String & String) -> String:
  (+alias, +name) = parts
  Text.choose(String,String.is_empty(name),adapted_name(alias),alias ++ "." ++ adapted_name(name))

def adapter_type(fn: String) -> String:
  qualified_type(Text.split_first(fn, '.'))

def bind(checks: List<&2, Conversion>, +name: String, result: String) -> String:
  match checks:
    case Nil{}: result
    case Conversion{+fn, +v} <> rest:
      "Result.bind(&2, &2, String, " ++ adapter_type(fn) ++ ", " ++ name ++ ", " ++ fn ++ "(" ++ v ++ "), " ++
      v ++ "_decoded => " ++ bind(rest, name, result) ++ ")"

def outcome(body: Assembly, name: String, ctor: String) -> String:
  Assembly{values, checks} = body
  bind(checks, name, "Done{" ++ constructed(ctor, values) ++ "}")

def captures(+name: String, ctor: String, +items: List<&2, Json.Json>) -> List<&2, String>:
  +vars = variables(paths(items), 0n)
  body = outcome(assemble(items, vars), name, ctor)
  ["~" ++ name, "~(" ++ String.join(List.append(&2, String, Doc.map2(~Text.Field, ~String, ~variable, vars), [body]), " => ") ++ ")"]
