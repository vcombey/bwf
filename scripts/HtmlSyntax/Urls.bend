import Base
import ./Forms.bend as Forms
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Error is Data:
  At{pos: Nat, message: String}

type Match is Data:
  NoMatch{}
  Literal{raw: String, end: Lex.Cursor}

def ResultOf(-A: Data) -> Type:
  Result<&2, &2, Error, A>

def count_newlines(text: String) -> Nat:
  match text:
    case SNil{}: 0n
    case SCon{'\n', rest}: 1n+count_newlines(rest)
    case SCon{_, rest}: count_newlines(rest)

def slice(+start: Lex.Cursor, end: Lex.Cursor) -> String:
  String.take(Lex.text(start), Nat.sub(Lex.at(end), Lex.at(start)))

@unsafe
def triple_quote(source: String, +offset: Nat) -> Lex.Cursor:
  match source:
    case SNil{}: Lex.Cursor{"", offset}
    case SCon{'\\', SCon{_, tail}}: triple_quote(tail, Nat.add(offset, 2n))
    case SCon{+c, +tail}:
      +cur : Lex.Cursor = Lex.Cursor{SCon{c, tail}, offset}
      Lex.select(Lex.Cursor, Lex.begins(cur, "\"\"\""),
        _ => Lex.advance(cur, 3n),
        _ => triple_quote(tail, Nat.add(offset, 1n)))

def skip_quoted(+cursor: Lex.Cursor) -> Lex.Cursor:
  Lex.select(Lex.Cursor, Lex.begins(cursor, "\"\"\""),
    _ =>
      +after = Lex.advance(cursor, 3n)
      triple_quote(Lex.text(after), Lex.at(after)),
    _ => Lex.quote_finish(Lex.quote(cursor, True{}, False{}), cursor))

def skip_comment(+cursor: Lex.Cursor) -> Lex.Cursor:
  Lex.select(Lex.Cursor, Lex.begins(cursor, "#{"),
    _ => Lex.comment(cursor, "#{", "#}"),
    _ => Lex.rest(Lex.token(cursor, Lex.Line{})))

def def_name(parts: String & Lex.Cursor) -> Bool:
  (name, after_name) = parts
  +after_space = Lex.rest(Lex.token(after_name, Lex.Horizontal{}))
  String.eq(name, "url") && Lex.begins(after_space, "(")

def is_def_url(+cursor: Lex.Cursor) -> Bool:
  +after_unsafe = Lex.select(Lex.Cursor, Lex.begins(cursor, "@unsafe"),
    _ =>
      +tail = Lex.advance(cursor, 7n)
      +next = Lex.rest(Lex.token(tail, Lex.Horizontal{}))
      Text.choose(Lex.Cursor, Nat.is_gt(Lex.at(next), Lex.at(tail)), next, cursor),
    _ => cursor)
  Lex.select(Bool, Lex.begins(after_unsafe, "def"),
    _ =>
      +after_def = Lex.advance(after_unsafe, 3n)
      +before_name = Lex.rest(Lex.token(after_def, Lex.Horizontal{}))
      Lex.select(Bool, Nat.is_gt(Lex.at(before_name), Lex.at(after_def)),
        _ => def_name(Lex.token(before_name, Lex.Identifier{})),
        _ => False{}),
    _ => False{})

@unsafe
def scan_shadowed(+cursor: Lex.Cursor, +line_start: Bool) -> Bool:
  match cursor:
    case Lex.Cursor{SNil{}, _}: False{}
    case Lex.Cursor{SCon{+c, _}, _}:
      Lex.select(Bool, Lex.begins(cursor, "#"),
        _ => scan_shadowed(skip_comment(cursor), False{}),
        _ => Lex.select(Bool, Char.is_eq(c, '"') || Char.is_eq(c, '\''),
          _ => scan_shadowed(skip_quoted(cursor), False{}),
          _ => Lex.select(Bool, Char.is_eq(c, '\n'),
            _ => scan_shadowed(Lex.advance(cursor, 1n), True{}),
            _ => Lex.select(Bool, line_start && is_def_url(cursor),
              _ => True{},
              _ => scan_shadowed(Lex.advance(cursor, 1n), False{})))))

def shadowed(+source: String) -> Bool:
  Lex.select(Bool, String.contains(source, "def") && String.contains(source, "url"),
    _ => scan_shadowed(Lex.Cursor{source, 0n}, True{}),
    _ => False{})

def match_quoted(found: Maybe<&2, Lex.Cursor>, +arg_start: Lex.Cursor) -> Match:
  match found:
    case None{}: NoMatch{}
    case Some{+arg_end}:
      +close = Lex.rest(Lex.token(arg_end, Lex.Whitespace{}))
      Lex.select(Match, Lex.begins(close, ")"),
        _ => Literal{slice(arg_start, arg_end), Lex.advance(close, 1n)},
        _ => NoMatch{})

def match_literal(+after_url: Lex.Cursor) -> Match:
  +open = Lex.rest(Lex.token(after_url, Lex.Horizontal{}))
  Lex.select(Match, Lex.begins(open, "("),
    _ =>
      +arg_start = Lex.rest(Lex.token(Lex.advance(open, 1n), Lex.Whitespace{}))
      Lex.select(Match, Lex.begins(arg_start, "\"") && Bool.not(Lex.begins(arg_start, "\"\"\"")),
        _ => match_quoted(Lex.quote(arg_start, True{}, False{}), arg_start),
        _ => NoMatch{}),
    _ => NoMatch{})

def format_replacement(+expr: String, +newlines: Nat) -> String:
  Text.choose(String, Nat.is_eq(newlines, 0n), expr, "(" ++ expr ++ String.repeat("\n", newlines) ++ ")")

def resolved(checked: Forms.Checked(Forms.Link), +original: String, +pos: Nat) -> ResultOf(String):
  match checked:
    case Fail{msg}: Fail{At{pos, msg}}
    case Done{Forms.Link{_, expr, _}}: Done{format_replacement(expr, count_newlines(original))}

def resolve_call(raw: String, original: String, pos: Nat, routes: Json.Json, destination: Bool) -> ResultOf(String):
  checked : Forms.Checked(Forms.Link) = do Result<&2, &2, String, Forms.Link>:
    +spec : String <- Forms.literal(Json.parse(raw))
    use : Forms.UrlUse = Text.choose(Forms.UrlUse, destination, Forms.Redirect{}, Forms.GetLink{})
    Forms.resolve(Text.split_first(spec, '?'), routes, spec, False{}, use, "GET", "", [])
  resolved(checked, original, pos)

# Only the destination argument of a redirect keeps the typed GET value.
# Nested expressions (including calls in the session arguments) render strings.
def redirect_args(word: String, qualified: Bool) -> Nat:
  match word:
    case "redirect": Text.choose(Nat, qualified, 0n, 1n)
    case "redirect_to": Text.choose(Nat, qualified, 1n, 0n)
    case "To": Text.choose(Nat, qualified, 1n, 0n)
    case "SignIn": Text.choose(Nat, qualified, 3n, 0n)
    case "SignOut": Text.choose(Nat, qualified, 2n, 0n)
    case _: 0n

def advance_args(stack: List<&2, Nat>) -> List<&2, Nat>:
  match stack:
    case Nil{}: []
    case n <> tail: Nat.sub(n, 1n) <> tail

def scope(c: Char, +stack: List<&2, Nat>, pending: Nat) -> List<&2, Nat>:
  match c:
    case '(': pending <> stack
    case '{': pending <> stack
    case '[': 0n <> stack
    case ')': List.drop(&2, Nat, stack, 1n)
    case '}': List.drop(&2, Nat, stack, 1n)
    case ']': List.drop(&2, Nat, stack, 1n)
    case ',': advance_args(stack)
    case _: stack

@unsafe
def scan(+cursor: Lex.Cursor, +chunk: Lex.Cursor, +pieces: List<&2, String>, +blocked: Bool, +base: Nat, +routes: Json.Json,
         +stack: List<&2, Nat>, +pending: Nat) -> ResultOf(String):
  match cursor:
    case Lex.Cursor{SNil{}, _}: Done{String.join(List.reverse(&2, String, Lex.text(chunk) <> pieces), "")}
    case Lex.Cursor{SCon{+c, _}, _}:
      Lex.select(ResultOf(String), Lex.begins(cursor, "#"),
        _ => scan(skip_comment(cursor), chunk, pieces, False{}, base, routes, stack, pending),
        _ => Lex.select(ResultOf(String), Char.is_eq(c, '"') || Char.is_eq(c, '\''),
          _ => scan(skip_quoted(cursor), chunk, pieces, False{}, base, routes, stack, 0n),
          _ => Lex.select(ResultOf(String), Lex.identifier_start(c),
            _ => identifier(Lex.token(cursor, Lex.Identifier{}), cursor, chunk, pieces, blocked, base, routes, stack),
            _ => scan(Lex.advance(cursor, 1n), chunk, pieces, Char.is_eq(c, '.') || Char.is_digit(c), base, routes,
              scope(c, stack, pending), Text.choose(Nat, Char.is_space(c), pending, 0n)))))

def matched(found: Match, +cursor: Lex.Cursor, +after_word: Lex.Cursor, +chunk: Lex.Cursor,
            +pieces: List<&2, String>, +base: Nat, +routes: Json.Json, +stack: List<&2, Nat>) -> ResultOf(String):
  match found:
    case NoMatch{}: scan(after_word, chunk, pieces, False{}, base, routes, stack, 0n)
    case Literal{raw, +call_end}:
      +prefix = slice(chunk, cursor)
      destination = Nat.is_eq(Maybe.default(&2, Nat, List.head(&2, Nat, stack), 0n), 1n)
      do Result<&2, &2, Error, String>:
        rep : String <- resolve_call(raw, slice(cursor, call_end), Nat.add(base, Lex.at(cursor)), routes, destination)
        scan(call_end, call_end, rep <> prefix <> pieces, False{}, base, routes, stack, 0n)

def identifier(parts: String & Lex.Cursor, +cursor: Lex.Cursor, +chunk: Lex.Cursor, +pieces: List<&2, String>,
               +blocked: Bool, +base: Nat, +routes: Json.Json, +stack: List<&2, Nat>) -> ResultOf(String):
  (+word, +after_word) = parts
  Lex.select(ResultOf(String), Bool.not(blocked) && String.eq(word, "url"),
    _ => matched(match_literal(after_word), cursor, after_word, chunk, pieces, base, routes, stack),
    _ => scan(after_word, chunk, pieces, False{}, base, routes, stack, redirect_args(word, blocked)))

def rewrite(+text: String, +base: Nat, +routes: Json.Json) -> ResultOf(String):
  Lex.select(ResultOf(String), Forms.no_routes(routes) || Bool.not(String.contains(text, "url")),
    _ => Done{text},
    _ =>
      +start : Lex.Cursor = Lex.Cursor{text, 0n}
      scan(start, start, [], False{}, base, routes, [], 0n))

def rewrite_module(+source: String, +routes: Json.Json) -> ResultOf(String):
  Lex.select(ResultOf(String), Forms.no_routes(routes) || Bool.not(String.contains(source, "url")) || shadowed(source),
    _ => Done{source},
    _ => rewrite(source, 0n, routes))
