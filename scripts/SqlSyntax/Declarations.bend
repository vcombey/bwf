import Base
import ./Parser.bend as P
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def skip(cursor: Lex.Cursor) -> Lex.Cursor:
  Lex.rest(Lex.token(cursor, Lex.Whitespace{}))

def next_line(cursor: Lex.Cursor) -> Lex.Cursor:
  +end = Lex.rest(Lex.token(cursor, Lex.Line{}))
  Lex.select(Lex.Cursor, Lex.begins(end, "\n"), _ => Lex.advance(end, 1n), _ => end)

def word(cursor: Lex.Cursor) -> Lex.Cursor:
  Lex.rest(Lex.token(cursor, Lex.Qualified{}))

def after_keyword(+cursor: Lex.Cursor, name: String) -> Lex.Cursor:
  +end = word(cursor)
  Lex.select(Lex.Cursor, String.eq(P.source_part(cursor, end), name), _ => P.whitespace(end), _ => Lex.Cursor{"", 0n})

def binder(+text: String) -> String:
  match text:
    case SCon{'+', rest}: rest
    case SCon{'-', rest}: rest
    case SCon{'~', rest}: rest
    case _: text

def parameter(text: String, +fields: List<&2, Text.Field>) -> List<&2, Text.Field>:
  +start : Lex.Cursor = Lex.Cursor{binder(String.trim(text)), 0n}
  +tail = word(start)
  +name = P.source_part(start, tail)
  +colon = skip(tail)
  +kind = String.trim(Lex.text(Lex.advance(colon, 1n)))
  Text.choose(List<&2, Text.Field>, Lex.begins(colon, ":") && Bool.not(String.is_empty(name) || String.is_empty(kind)),
    Text.Field{name, kind} <> fields, fields)

def closing(c: Char) -> String:
  match c:
    case '(': ")"
    case '<': ">"
    case '[': "]"
    case '{': "}"
    case _: ""

def parameters(text: String, +stack: String, +part: String, +fields: List<&2, Text.Field>) -> List<&2, Text.Field>:
  match text:
    case SNil{}: List.reverse(&2, Text.Field, parameter(String.reverse(part), fields))
    case SCon{'-', SCon{'>', rest}}: parameters(rest, stack, SCon{'>', SCon{'-', part}}, fields)
    case SCon{+c, +rest}:
      +next : String = SCon{c, part}
      +close = closing(c)
      Lex.select(List<&2, Text.Field>, Bool.not(String.is_empty(close)),
        _ => parameters(rest, close ++ stack, next, fields),
        _ => Lex.select(List<&2, Text.Field>, String.starts_with(stack, Char.show(c)),
          _ => parameters(rest, String.drop(stack, 1n), next, fields),
          _ => Lex.select(List<&2, Text.Field>, Char.is_eq(c, ',') && String.is_empty(stack),
            _ => parameters(rest, "", "", parameter(String.reverse(part), fields)),
            _ => parameters(rest, stack, next, fields))))

def pairs(fields: List<&2, Text.Field>) -> List<&2, Json.Json>:
  match fields:
    case Nil{}: []
    case Text.Field{name, kind} <> rest: Json.Arr{[Json.Str{name}, Json.Str{kind}]} <> pairs(rest)

type Function is Data:
  Function{start: Nat, end: Nat, name: String, result: String, params: List<&2, Text.Field>}

def result_name(+after: Lex.Cursor) -> String:
  +arrow = skip(after)
  +start = skip(Lex.advance(arrow, 2n))
  +end = word(start)
  name = P.source_part(start, end)
  Text.choose(String, Lex.begins(arrow, "->") && Lex.begins(skip(end), ":"), name, "")

def signature(close: Maybe<&2, Lex.Cursor>, start: Nat, name: String, content: Lex.Cursor) -> Maybe<&2, Function>:
  match close:
    case None{}: None{}
    case Some{+end}:
      +after = Lex.advance(end, 1n)
      fields = parameters(P.source_part(content, end), "", "", [])
      Some{Function{start, Lex.at(after), name, result_name(after), fields}}

def function(+cursor: Lex.Cursor, start: Nat) -> Maybe<&2, Function>:
  +tail = word(cursor)
  +name = P.source_part(cursor, tail)
  +mark = P.whitespace(tail)
  +content = Lex.advance(mark, 1n)
  Lex.select(Maybe<&2, Function>, Lex.begins(mark, "(") && Bool.not(String.is_empty(name)),
    _ => signature(Lex.balanced("(", ")", 1n, content), start, name, content), _ => None{})

def add(row: Maybe<&2, Function>, tail: List<&2, Function>) -> List<&2, Function>:
  match row:
    case None{}: tail
    case Some{value}: value <> tail

@unsafe
def functions(+cursor: Lex.Cursor, +found: List<&2, Function>) -> List<&2, Function>:
  match cursor:
    case Lex.Cursor{SNil{}, _}: found
    case Lex.Cursor{_, at}:
      +declaration = Lex.select(Lex.Cursor, Lex.begins(cursor, "@unsafe"), _ => P.whitespace(Lex.advance(cursor, 7n)), _ => cursor)
      functions(next_line(cursor), add(function(after_keyword(declaration, "def"), at), found))

def descriptors(xs: List<&2, Function>, acc: List<&2, Json.Json>) -> List<&2, Json.Json>:
  match xs:
    case Nil{}: acc
    case Function{start, end, name, result, fields} <> rest:
      descriptors(rest, Json.Arr{[Json.Number{Nat.show(start)}, Json.Number{Nat.show(end)}, Json.Str{name},
        P.optional(result), Json.Arr{pairs(fields)}]} <> acc)

def field_names(fields: List<&2, Text.Field>) -> List<&2, Json.Json>:
  match fields:
    case Nil{}: []
    case Text.Field{name, _} <> rest: Json.Str{name} <> field_names(rest)

# Skip comments and quoted tokens without changing newlines or code-point offsets.
def blank(text: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{'\n', rest}: SCon{'\n', blank(rest)}
    case SCon{_, rest}: SCon{' ', blank(rest)}

@unsafe
def mask(+cursor: Lex.Cursor) -> String:
  match cursor:
    case Lex.Cursor{SNil{}, _}: ""
    case Lex.Cursor{SCon{+c, tail}, at}:
      +next = Lex.select(Lex.Cursor, Lex.begins(cursor, "#{"), _ => Lex.comment(cursor, "#{", "#}"), _ =>
        Lex.select(Lex.Cursor, Lex.begins(cursor, "#"), _ => Lex.rest(Lex.token(cursor, Lex.Line{})), _ =>
          Lex.select(Lex.Cursor, Char.is_eq(c, '"') || Char.is_eq(c, '\''), _ => Lex.quote_finish(Lex.quote(cursor, True{}, False{}), cursor), _ => cursor)))
      Lex.select(String, Nat.is_eq(Lex.at(next), at), _ => SCon{c, mask(Lex.Cursor{tail, Nat.add(at, 1n)})},
        _ => blank(P.source_part(cursor, next)) ++ mask(next))

@unsafe
def body_end(+cursor: Lex.Cursor) -> Lex.Cursor:
  match cursor:
    case Lex.Cursor{SNil{}, _}: cursor
    case Lex.Cursor{SCon{c, _}, _}:
      Lex.select(Lex.Cursor, Char.is_space(c), _ => body_end(next_line(cursor)), _ => cursor)

def shape(close: Maybe<&2, Lex.Cursor>, +name: String, start: Lex.Cursor, typed: Bool) -> Json.Json:
  match close:
    case None{}: Json.Null{}
    case Some{+end}:
      +params = parameters(P.source_part(start, end), "", "", [])
      +fields = Text.choose(List<&2, Json.Json>, typed, pairs(params), field_names(params))
      Text.choose(Json.Json, Bool.not(String.is_empty(name) || List.is_empty(&2, Json.Json, fields)) &&
        String.is_empty(String.trim(Lex.text(Lex.advance(end, 1n)))), Json.Arr{[Json.Str{name}, Json.Arr{fields}]}, Json.Null{})

def constructor(content: Lex.Cursor, typed: Bool) -> Json.Json:
  +begin = skip(content)
  +tail = word(begin)
  name = P.source_part(begin, tail)
  +open = skip(tail)
  +start = Lex.advance(open, 1n)
  Lex.select(Json.Json, Lex.begins(open, "{"), _ => shape(Lex.balanced("{", "}", 1n, start), name, start, typed), _ => Json.Null{})

@unsafe
def record_with_types(+cursor: Lex.Cursor, +member: String, +typed: Bool) -> Json.Json:
  match cursor:
    case Lex.Cursor{SNil{}, _}: Json.Null{}
    case Lex.Cursor{_, _}:
      +line = next_line(cursor)
      +start = after_keyword(cursor, "type")
      +end = word(start)
      name = P.source_part(start, end)
      +colon = after_keyword(after_keyword(P.whitespace(end), "is"), "Data")
      Lex.select(Json.Json, String.eq(name, member) && Lex.begins(colon, ":"), _ =>
        constructor(Lex.Cursor{P.source_part(Lex.advance(colon, 1n), body_end(line)), 0n}, typed),
        _ => record_with_types(line, member, typed))

def record(cursor: Lex.Cursor, member: String) -> Json.Json:
  record_with_types(cursor, member, False{})
