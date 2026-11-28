import Base
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Parameter is Data:
  Parameter{code: String, start: Nat}

type Body is Data:
  Body{tokens: List<&2, String>, args: List<&2, Parameter>, next: Lex.Cursor}

type Query is Data:
  Query{start: Nat, end: Nat, body: Body, database: String, binding: String, record: String}

type Diagnostic is Data:
  Diagnostic{at: Nat, message: String}

def CursorResult() -> Data:
  Result<&2, &2, Diagnostic, Lex.Cursor>

def BodyResult() -> Data:
  Result<&2, &2, Diagnostic, Body>

type Scan is Data:
  Skip{next: Lex.Cursor}
  Found{query: Query}
  Invalid{at: Nat, message: String}

type Queries is Data:
  Queries{blocks: List<&2, Query>}
  Failure{at: Nat, message: String}

def fail(cursor: Lex.Cursor, error: String) -> BodyResult:
  Fail{Diagnostic{Lex.at(cursor), error}}

def source_part(+cursor: Lex.Cursor, next: Lex.Cursor) -> String:
  String.take(Lex.text(cursor), Nat.sub(Lex.at(next), Lex.at(cursor)))

def first_char(source: String) -> Char:
  match source:
    case SNil{}: Chr{0}
    case SCon{head, _}: head

def cursor_char(cursor: Lex.Cursor) -> Char:
  first_char(Lex.text(cursor))

def whitespace(cursor: Lex.Cursor) -> Lex.Cursor:
  Lex.rest(Lex.token(cursor, Lex.Horizontal{}))

def after_space(+start: Lex.Cursor, +end: Lex.Cursor) -> Bool:
  Nat.is_lt(Lex.at(start), Lex.at(end))

def insert_expression(result: Maybe<&2, Lex.Cursor>, +mark: Lex.Cursor, +code: Lex.Cursor,
                      resume: Lex.Cursor -> Parameter -> BodyResult) -> BodyResult:
  match result:
    case None{}: fail(code, "Expected } to close the Bend expression in SQL")
    case Some{+last}:
      +word = String.trim(source_part(code, last))
      Lex.select(BodyResult, String.is_empty(word),
        _ => fail(mark, "Expected a Bend expression in the SQL parameter"),
        _ => resume(Lex.advance(last, 1n), Parameter{word, Lex.at(mark)}))

def ends_in_sql_quote(result: Maybe<&2, Lex.Cursor>, +start: Lex.Cursor) -> CursorResult:
  match result:
    case Some{next}: Done{next}
    case None{}: Fail{Diagnostic{Nat.add(Lex.at(start), String.length(Lex.text(start))),
      "Unterminated PostgreSQL string or identifier in SQL block"}}

def dollar_end(result: Maybe<&2, Lex.Cursor>, begin: Lex.Cursor, tag: String) -> CursorResult:
  match result:
    case Some{next}: Done{next}
    case None{}: Fail{Diagnostic{Lex.at(begin), "Unterminated PostgreSQL dollar quote " ++ tag}}

def dollar_tag(parts: String & Lex.Cursor, +begin: Lex.Cursor) -> CursorResult:
  (name, +suffix) = parts
  Lex.select(CursorResult, Lex.begins(suffix, "$"), _ =>
    +delimiter = "$" ++ name ++ "$"
    +body = Lex.advance(suffix, 1n)
    dollar_end(Lex.until(delimiter, Lex.text(body), Lex.at(body)), begin, delimiter),
    _ => Done{Lex.advance(begin, 1n)})

def dollar(+mark: Lex.Cursor) -> CursorResult:
  +next = Lex.advance(mark, 1n)
  Lex.select(CursorResult, Char.is_digit(cursor_char(next)),
    _ => Fail{Diagnostic{Lex.at(mark), "Use a Bend interpolation instead of a positional SQL parameter"}},
    _ => dollar_tag(Lex.token(next, Lex.DollarTag{}), mark))

def escape_prefix(+cursor: Lex.Cursor) -> Bool:
  Lex.begins(cursor, "E'") || Lex.begins(cursor, "e'")

def sql_advance(+cursor: Lex.Cursor, +c: Char) -> Lex.Cursor:
  Lex.select(Lex.Cursor, Lex.sql_start(c),
    _ => Lex.rest(Lex.token(cursor, Lex.SqlWord{})),
    _ => Lex.select(Lex.Cursor, Char.is_space(c), _ => Lex.rest(Lex.token(cursor, Lex.Whitespace{})),
      _ => Lex.advance(cursor, 1n)))

def take_token(+cursor: Lex.Cursor) -> CursorResult:
  +escaped = escape_prefix(cursor)
  +quoted = Lex.begins(cursor, "\"") || Lex.begins(cursor, "'") || escaped
  Lex.select(CursorResult, quoted, _ =>
    +start = Lex.advance(cursor, Text.choose(Nat, escaped, 1n, 0n))
    ends_in_sql_quote(Lex.quote(start, escaped, True{}), start),
    _ => Lex.select(CursorResult, Lex.begins(cursor, "$"),
      _ => dollar(cursor),
      _ => Lex.select(CursorResult, Lex.begins(cursor, "--"),
        _ => Done{Lex.rest(Lex.token(cursor, Lex.Line{}))},
        _ => Lex.select(CursorResult, Lex.begins(cursor, "/*"),
          _ => Done{Lex.comment(cursor, "/*", "*/")},
          _ => Done{sql_advance(cursor, cursor_char(cursor))}))))

def next_token(result: CursorResult, resume: Lex.Cursor -> BodyResult) -> BodyResult:
  match result:
    case Done{following}: resume(following)
    case Fail{diagnostic}: Fail{diagnostic}

@unsafe
def read_body(+cursor: Lex.Cursor, +tokens: List<&2, String>, +parameters: List<&2, Parameter>, +index: Nat)
              -> BodyResult:
  Lex.select(BodyResult, String.is_empty(Lex.text(cursor)),
    _ => fail(cursor, "Unterminated SQL block"),
    _ => Lex.select(BodyResult, Lex.begins(cursor, "\"\"\""),
      _ => Done{Body{List.reverse(&2, String, tokens), List.reverse(&2, Parameter, parameters), Lex.advance(cursor, 3n)}},
      _ => Lex.select(BodyResult, Lex.begins(cursor, "${"), _ =>
        +code = Lex.advance(cursor, 2n)
        insert_expression(Lex.balanced("{", "}", 1n, code), cursor, code, next => parameter =>
          read_body(next, ("$" ++ Nat.show(index)) <> tokens, parameter <> parameters, Nat.add(index, 1n))),
        _ => next_token(take_token(cursor), +next =>
          read_body(next, source_part(cursor, next) <> tokens, parameters, index)))))

def make_query(result: BodyResult, start: Nat,
               database: String, binding: String, record: String) -> Scan:
  match result:
    case Fail{Diagnostic{offset, error}}: Invalid{offset, error}
    case Done{Body{tokens, values, +next}}:
      Found{Query{start, Lex.at(next), Body{tokens, values, next}, database, binding, record}}

def line_prefix(start_and_tail: String & String) -> String:
  (start, _) = start_and_tail
  String.reverse(start)

def identifier_entry(+text: String) -> String:
  Text.choose(String, Lex.identifier_start(first_char(text)) &&
    String.is_empty(Lex.text(Lex.rest(Lex.token(Lex.Cursor{text, 0n}, Lex.Identifier{})))), text, "")

def binding_name(+prefix: String) -> String:
  +trimmed = String.trim(prefix)
  +name = String.trim_end(String.take(trimmed, Nat.sub(String.length(trimmed), 2n)))
  +identifier = Text.choose(String, String.starts_with(name, "+"), String.drop(name, 1n), name)
  Text.choose(String, Lex.horizontal(first_char(prefix)) && String.ends_with(trimmed, "<-"),
    identifier_entry(identifier), "")

def binding(source: String, start: Nat) -> String:
  binding_name(line_prefix(Text.split_first(String.reverse(String.take(source, start)), '\n')))

def missing_record(start: Nat) -> Scan:
  Invalid{start, "Expected as RecordName followed by a triple-quoted SQL block"}

def begin_sql(+mark: Nat, +block: Lex.Cursor, +db: String, +bind: String, +record: String,
              statement: Bool, explicit: Bool) -> Scan:
  +quote = whitespace(block)
  Lex.select(Scan, after_space(block, quote) && Lex.begins(quote, "\"\"\""),
    _ => Lex.select(Scan, explicit && String.is_empty(db),
      _ => Invalid{mark, "Expected a database expression in sql(…)"},
      _ => Lex.select(Scan, Bool.not(statement) && String.is_empty(bind),
        _ => Invalid{mark, "Use an SQL block as a do binding: result <- sql \"\"\"…\"\"\""},
        _ => make_query(read_body(Lex.advance(quote, 3n), [], [], 1n), mark, db, bind, record))),
    _ => Text.choose(Scan, String.is_empty(record), Skip{block}, missing_record(mark)))

def with_record(record_and_end: String & Lex.Cursor, +mark: Nat, database: String, bind: String,
                statement: Bool, explicit: Bool) -> Scan:
  (+record, end) = record_and_end
  Lex.select(Scan, Lex.identifier_start(first_char(record)),
    _ => begin_sql(mark, end, database, bind, record, statement, explicit),
    _ => missing_record(mark))

def as_word(+source: Lex.Cursor) -> Bool:
  Lex.begins(source, "as") && Bool.not(Lex.in_class(Lex.Identifier{}, cursor_char(Lex.advance(source, 2n))))

def declaration(+at: Nat, +tail: Lex.Cursor, +db: String, +bind: String, +statement: Bool, +explicit: Bool) -> Scan:
  +space = whitespace(tail)
  Lex.select(Scan, after_space(tail, space) && as_word(space), _ =>
    +after_as = Lex.advance(space, 2n)
    +name = whitespace(after_as)
    Lex.select(Scan, after_space(after_as, name),
      _ => with_record(Lex.token(name, Lex.Qualified{}), at, db, bind, statement, explicit),
      _ => missing_record(at)),
    _ => begin_sql(at, tail, db, bind, "", statement, explicit))

def database_end(result: Maybe<&2, Lex.Cursor>, +code: Lex.Cursor, at: Nat, bind: String) -> Scan:
  match result:
    case None{}: Invalid{Lex.at(code), "Expected ) to close the Bend expression in SQL"}
    case Some{+end}: declaration(at, Lex.advance(end, 1n), String.trim(source_part(code, end)), bind, False{}, True{})

def sql_binding(+start: Nat, +tail: Lex.Cursor, +bind: String) -> Scan:
  +possible = whitespace(tail)
  Lex.select(Scan, Lex.begins(possible, "("), _ =>
    +expression = Lex.advance(possible, 1n)
    Lex.select(Scan, String.is_empty(bind), _ => Skip{expression},
      _ => database_end(Lex.balanced("(", ")", 1n, expression), expression, start, bind)),
    _ => declaration(start, tail, "", bind, False{}, False{}))

def name_token(parts: String & Lex.Cursor, +source: String, +initial: Nat) -> Scan:
  (+word, +end) = parts
  Lex.select(Scan, String.eq(word, "sql"),
    _ => sql_binding(initial, end, binding(source, initial)),
    _ => Lex.select(Scan, String.eq(word, "statement"),
      _ => declaration(initial, end, "", "", True{}, False{}), _ => Skip{end}))

def advance_nonword(+cursor: Lex.Cursor) -> Lex.Cursor:
  Lex.select(Lex.Cursor, Lex.begins(cursor, "#{"), _ => Lex.comment(cursor, "#{", "#}"),
    _ => Lex.select(Lex.Cursor, Lex.begins(cursor, "#"), _ => Lex.rest(Lex.token(cursor, Lex.Line{})),
      _ => Lex.select(Lex.Cursor, Lex.begins(cursor, "\"") || Lex.begins(cursor, "'"),
        _ => Lex.quote_finish(Lex.quote(cursor, True{}, False{}), cursor),
        _ => Lex.advance(cursor, 1n))))

def next(query: Query) -> Lex.Cursor:
  match query:
    case Query{_, _, Body{_, _, tail}, _, _, _}: tail

@unsafe
def source_scan(+source: String, +cursor: Lex.Cursor, +blocks: List<&2, Query>) -> Queries:
  Lex.select(Queries, String.is_empty(Lex.text(cursor)), _ => Queries{List.reverse(&2, Query, blocks)},
    _ => Lex.select(Queries, Lex.identifier_start(cursor_char(cursor)),
      _ => continue_scan(name_token(Lex.token(cursor, Lex.Qualified{}), source, Lex.at(cursor)),
        block => following => source_scan(source, following, List.append(&2, Query, block, blocks))),
      _ => source_scan(source, advance_nonword(cursor), blocks)))

def continue_scan(result: Scan, resume: List<&2, Query> -> Lex.Cursor -> Queries) -> Queries:
  match result:
    case Skip{next}: resume([], next)
    case Found{+query}: resume([query], next(query))
    case Invalid{offset, error}: Failure{offset, error}

def optional(text: String) -> Json.Json:
  match text:
    case SNil{}: Json.Null{}
    case _: Json.Str{text}

def json_strings(items: List<&2, String>) -> List<&2, Json.Json>:
  match items:
    case Nil{}: []
    case item <> rest: Json.Str{item} <> json_strings(rest)

def json_args(items: List<&2, Parameter>) -> List<&2, Json.Json>:
  match items:
    case Nil{}: []
    case Parameter{expression, at} <> rest:
      Json.Arr{[Json.Str{expression}, Json.Number{Nat.show(at)}]} <> json_args(rest)

def json_queries(items: List<&2, Query>) -> List<&2, Json.Json>:
  match items:
    case Nil{}: []
    case Query{start, end, Body{tokens, values, _}, database, bind, record} <> rest:
      Json.Arr{[Json.Number{Nat.show(start)}, Json.Number{Nat.show(end)}, Json.Arr{json_strings(tokens)},
        Json.Arr{json_args(values)}, optional(database), optional(bind), optional(record)]} <> json_queries(rest)

def json_scan(result: Queries) -> Json.Json:
  match result:
    case Queries{blocks}: Json.Arr{json_queries(blocks)}
    case Failure{offset, error}: Json.Obj{[("offset", Json.Number{Nat.show(offset)}), ("error", Json.Str{error})]}
