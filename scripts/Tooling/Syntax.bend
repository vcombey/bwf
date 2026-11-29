import Base

type Cursor is Data:
  Cursor{text: String, position: Nat}

type Class is Data:
  Horizontal{}
  Whitespace{}
  Identifier{}
  Qualified{}
  SqlWord{}
  DollarTag{}
  Line{}

def at(cursor: Cursor) -> Nat:
  match cursor:
    case Cursor{_, position}: position

def text(cursor: Cursor) -> String:
  match cursor:
    case Cursor{value, _}: value

def advance(cursor: Cursor, +count: Nat) -> Cursor:
  match cursor:
    case Cursor{input, offset}: Cursor{String.drop(input, count), Nat.add(offset, count)}

def begins(cursor: Cursor, value: String) -> Bool:
  String.starts_with(text(cursor), value)

def horizontal(+c: Char) -> Bool:
  Char.is_eq(c, ' ') || Char.is_eq(c, '\t')

def identifier_start(+c: Char) -> Bool:
  Char.is_alpha(c) || Char.is_eq(c, '_')

def sql_start(+c: Char) -> Bool:
  identifier_start(c) || U32.is_ge(Char.to_u32(c), 128)

def in_class(kind: Class, +c: Char) -> Bool:
  match kind:
    case Horizontal{}: horizontal(c)
    case Whitespace{}: Char.is_space(c)
    case Identifier{}: identifier_start(c) || Char.is_digit(c)
    case Qualified{}: sql_start(c) || Char.is_digit(c) || Char.is_eq(c, '.')
    case SqlWord{}: sql_start(c) || Char.is_digit(c) || Char.is_eq(c, '$')
    case DollarTag{}: sql_start(c) || Char.is_digit(c)
    case Line{}: Bool.not(Char.is_eq(c, '\n'))

def select(-A: Type, condition: Bool, yes: Unit -> A, no: Unit -> A) -> A:
  match condition:
    case True{}: yes(Unit{})
    case False{}: no(Unit{})

def scan(+kind: Class, remaining: String, +offset: Nat, +reverse: String) -> String & Cursor:
  match remaining:
    case SNil{}: (String.reverse(reverse), Cursor{"", offset})
    case SCon{+c, +rest}:
      select(String & Cursor, in_class(kind, c),
        _ => scan(kind, rest, Nat.add(offset, 1n), SCon{c, reverse}),
        _ => (String.reverse(reverse), Cursor{SCon{c, rest}, offset}))

def token(cursor: Cursor, kind: Class) -> String & Cursor:
  match cursor:
    case Cursor{input, offset}: scan(kind, input, offset, "")

def rest(parts: String & Cursor) -> Cursor:
  (_, following) = parts
  following

@unsafe
def quoted(+needle: Char, +escaped: Bool, +doubled: Bool, source: String, +offset: Nat) -> Maybe<&2, Cursor>:
  match source:
    case SNil{}: None{}
    case SCon{'\\', SCon{+next, +tail}}:
      select(Maybe<&2, Cursor>, escaped,
        _ => quoted(needle, escaped, doubled, tail, Nat.add(offset, 2n)),
        _ => quoted(needle, escaped, doubled, SCon{next, tail}, Nat.add(offset, 1n)))
    case SCon{+head, +tail}:
      select(Maybe<&2, Cursor>, Char.is_eq(head, needle),
        _ => select(Maybe<&2, Cursor>, doubled && String.starts_with(tail, Char.show(needle)),
          _ => quoted(needle, escaped, doubled, String.drop(tail, 1n), Nat.add(offset, 2n)),
          _ => Some{Cursor{tail, Nat.add(offset, 1n)}}),
        _ => quoted(needle, escaped, doubled, tail, Nat.add(offset, 1n)))

def quote(cursor: Cursor, escapes: Bool, double: Bool) -> Maybe<&2, Cursor>:
  match cursor:
    case Cursor{SCon{needle, tail}, offset}: quoted(needle, escapes, double, tail, Nat.add(offset, 1n))
    case Cursor{SNil{}, _}: None{}

@unsafe
def nested(+open: String, +close: String, +depth: Nat, tail: String, +offset: Nat) -> Cursor:
  match tail:
    case SNil{}: Cursor{"", offset}
    case SCon{+c, +following}:
      +current : Cursor = Cursor{SCon{c, following}, offset}
      select(Cursor, begins(current, open),
        _ =>
          +next = advance(current, String.length(open))
          nested(open, close, Nat.add(depth, 1n), text(next), at(next)),
        _ => select(Cursor, begins(current, close),
          _ =>
            +next = advance(current, String.length(close))
            select(Cursor, Nat.is_eq(depth, 1n), _ => next,
              _ => nested(open, close, Nat.sub(depth, 1n), text(next), at(next))),
          _ => nested(open, close, depth, following, Nat.add(offset, 1n))))

def comment(+cursor: Cursor, +opening: String, closing: String) -> Cursor:
  +after = advance(cursor, String.length(opening))
  nested(opening, closing, 1n, text(after), at(after))

def until(+marker: String, source: String, +offset: Nat) -> Maybe<&2, Cursor>:
  match source:
    case SNil{}: None{}
    case SCon{+head, +following}:
      +cursor : Cursor = Cursor{SCon{head, following}, offset}
      select(Maybe<&2, Cursor>, begins(cursor, marker),
        _ => Some{advance(cursor, String.length(marker))},
        _ => until(marker, following, Nat.add(offset, 1n)))

def quote_finish(result: Maybe<&2, Cursor>, +mark: Cursor) -> Cursor:
  match result:
    case Some{cursor}: cursor
    case None{}: advance(mark, 1n)

@unsafe
def balanced(+opening: String, +closing: String, +depth: Nat, +cursor: Cursor) -> Maybe<&2, Cursor>:
  +value = text(cursor)
  select(Maybe<&2, Cursor>, String.is_empty(value), _ => None{}, _ =>
    select(Maybe<&2, Cursor>, begins(cursor, "#{"),
      _ => balanced(opening, closing, depth, comment(cursor, "#{", "#}")),
      _ => select(Maybe<&2, Cursor>, begins(cursor, "#"),
        _ => balanced(opening, closing, depth, rest(token(cursor, Line{}))),
        _ => select(Maybe<&2, Cursor>, begins(cursor, "\"") || begins(cursor, "'"),
          _ => balanced(opening, closing, depth, quote_finish(quote(cursor, True{}, False{}), cursor)),
          _ => select(Maybe<&2, Cursor>, begins(cursor, opening),
            _ => balanced(opening, closing, Nat.add(depth, 1n), advance(cursor, String.length(opening))),
            _ => select(Maybe<&2, Cursor>, begins(cursor, closing),
              _ => select(Maybe<&2, Cursor>, Nat.is_eq(depth, 1n),
                _ => Some{cursor}, _ => balanced(opening, closing, Nat.sub(depth, 1n), advance(cursor, String.length(closing)))),
              _ => balanced(opening, closing, depth, advance(cursor, 1n))))))))
