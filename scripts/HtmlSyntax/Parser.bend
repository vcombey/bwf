import Base
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

type Node is Data:
  Raw{start: Nat, end: Nat}
  Tag{name: String, start: Nat, opening_end: Nat, end: Nat, empty: Bool, attrs: List<&2, Node>, children: List<&2, Node>}
  Attribute{name: String, value: List<&2, Node>}
  Static{start: Nat, end: Nat}
  Hole{at: Nat, end: Nat, explicit: Bool, code: List<&2, Node>}

type Mode is Data:
  BendCode{start: Nat, depth: Nat, operand: Bool, inside: Bool}
  Element{at: Nat}
  Attributes{name: String, start: Nat, fields: List<&2, Node>}
  Children{name: String}

type Parsed is Data:
  Parsed{nodes: List<&2, Node>, rest: Lex.Cursor}
  Invalid{at: Nat, message: String}

type ScanKind is Data:
  NameChars{}
  WordChars{}
  TextChars{}

def error(cursor: Lex.Cursor, message: String) -> Parsed:
  Invalid{Lex.at(cursor), message}

def connect(parsed: Parsed, next: List<&2, Node> -> Lex.Cursor -> Parsed) -> Parsed:
  match parsed:
    case Invalid{at, message}: Invalid{at, message}
    case Parsed{nodes, cursor}: next(nodes, cursor)

def prepend(front: List<&2, Node>, parsed: Parsed) -> Parsed:
  match parsed:
    case Invalid{at, message}: Invalid{at, message}
    case Parsed{nodes, cursor}: Parsed{List.append(&2, Node, front, nodes), cursor}

def name_start(+c: Char) -> Bool:
  Char.is_alpha(c) || String.contains("_:", Char.show(c))

def name_character(+c: Char) -> Bool:
  name_start(c) || Char.is_digit(c) || String.contains(".-", Char.show(c))

def code_word(+c: Char) -> Bool:
  Char.is_alpha(c) || Char.is_digit(c) || Char.is_eq(c, '_')

def name_follows(source: String) -> Bool:
  match source:
    case SCon{c, _}: name_start(c)
    case SNil{}: False{}

def scan_character(kind: ScanKind, +c: Char) -> Bool:
  match kind:
    case NameChars{}: name_character(c)
    case WordChars{}: code_word(c)
    case TextChars{}: Bool.not(Char.is_eq(c, '<') || Char.is_eq(c, '{'))

def scan(+kind: ScanKind, source: String, +at: Nat, +reversed: String) -> String & Lex.Cursor:
  match source:
    case SNil{}: (String.reverse(reversed), Lex.Cursor{"", at})
    case SCon{+c, +rest}:
      Lex.select(String & Lex.Cursor, scan_character(kind, c),
        _ => scan(kind, rest, Nat.add(at, 1n), SCon{c, reversed}),
        _ => (String.reverse(reversed), Lex.Cursor{SCon{c, rest}, at}))

def token(cursor: Lex.Cursor, kind: ScanKind) -> String & Lex.Cursor:
  match cursor:
    case Lex.Cursor{source, at}: scan(kind, source, at, "")

def discard(value: String & Lex.Cursor) -> Lex.Cursor:
  (_, rest) = value
  rest

def spaces(cursor: Lex.Cursor) -> Lex.Cursor:
  Lex.rest(Lex.token(cursor, Lex.Whitespace{}))

def available_quote(result: Maybe<&2, Lex.Cursor>, +failure: Nat, next: Lex.Cursor -> Parsed) -> Parsed:
  match result:
    case None{}: Invalid{failure, "Unterminated string"}
    case Some{cursor}: next(cursor)

def raw(+start: Nat, +end: Nat) -> List<&2, Node>:
  Text.choose(List<&2, Node>, Nat.is_eq(start, end), [], [Raw{start, end}])

def early(s: String) -> Bool:
  List.contains(~String, ~String.eq, [":", "=", "=>", "(", "[", "{", ",", "<>", "return"], s)

def void_tag(s: String) -> Bool:
  List.contains(~String, ~String.eq,
    ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"],
    String.to_lower(s))

def forbidden_tag(s: String) -> Bool:
  +name = String.to_lower(s)
  String.eq(name, "style") || String.eq(name, "script")

def split_tag(name_and_rest: String & Lex.Cursor, handle: String -> Lex.Cursor -> Parsed) -> Parsed:
  (name, cursor) = name_and_rest
  handle(name, cursor)

def end_tag(+name: String, closing: String & Lex.Cursor) -> Parsed:
  (+actual, +cursor) = closing
  +end = spaces(cursor)
  Text.choose(Parsed, String.eq(name, actual),
    Text.choose(Parsed, Lex.begins(end, ">"), Parsed{[], Lex.advance(end, 1n)}, error(end, "Expected '>'")),
    error(cursor, "Expected </" ++ name ++ ">, found </" ++ actual ++ ">"))

def attribute_field(name: String, value: List<&2, Node>, fields: List<&2, Node>) -> List<&2, Node>:
  Attribute{name, value} <> fields

def finish_tag(+name: String, start: Nat, +body: Lex.Cursor, closed: Bool, fields: List<&2, Node>,
               children: Lex.Cursor -> Parsed) -> Parsed:
  match closed:
    case True{}:
      +opening = Lex.at(body)
      Parsed{[Tag{name, start, opening, opening, void_tag(name), List.reverse(&2, Node, fields), []}], body}
    case False{}:
      opening = Lex.at(body)
      connect(children(body), nodes => +cursor =>
        Parsed{[Tag{name, start, opening, Lex.at(cursor), False{}, List.reverse(&2, Node, fields), nodes}], cursor})

def source_token(+cursor: Lex.Cursor, +source: String) -> String & Lex.Cursor:
  match source:
    case SCon{+c, _}:
      Text.choose(String & Lex.Cursor, code_word(c), token(cursor, WordChars{}),
        Text.choose(String & Lex.Cursor, Lex.begins(cursor, "=>"), ("=>", Lex.advance(cursor, 2n)),
          Text.choose(String & Lex.Cursor, Lex.begins(cursor, "<>"), ("<>", Lex.advance(cursor, 2n)),
            (Char.show(c), Lex.advance(cursor, 1n)))))
    case SNil{}: ("", cursor)

def brace_depth(+depth: Nat, +word: String) -> Nat:
  Text.choose(Nat, String.eq(word, "{"), Nat.add(depth, 1n),
    Text.choose(Nat, String.eq(word, "}"), Nat.sub(depth, 1n), depth))

@unsafe
def parse(mode: Mode, +cursor: Lex.Cursor) -> Parsed:
  match mode:
    case BendCode{+start, +depth, +operand, +inside}:
      +source = Lex.text(cursor)
      +at = Lex.at(cursor)
      Lex.select(Parsed, String.is_empty(source),
        _ => Text.choose(Parsed, inside, error(cursor, "Unterminated HTML expression"), Parsed{raw(start, at), cursor}),
        _ => Lex.select(Parsed, inside && Nat.is_eq(depth, 0n) && Lex.begins(cursor, "}"),
          _ => Parsed{raw(start, at), Lex.advance(cursor, 1n)},
          _ => Lex.select(Parsed, Lex.begins(cursor, "#"),
            _ => parse(BendCode{start, depth, operand, inside}, Lex.rest(Lex.token(cursor, Lex.Line{}))),
            _ => Lex.select(Parsed, Lex.begins(cursor, "\"\"\""),
              _ => available_quote(Lex.until("\"\"\"", Lex.text(Lex.advance(cursor, 3n)), Nat.add(at, 3n)), at,
                next => parse(BendCode{start, depth, False{}, inside}, next)),
              _ => Lex.select(Parsed, Lex.begins(cursor, "\"") || Lex.begins(cursor, "'"),
                _ => available_quote(Lex.quote(cursor, True{}, False{}), at, next => parse(BendCode{start, depth, False{}, inside}, next)),
                _ => Lex.select(Parsed, operand && Lex.begins(cursor, "<") && (Lex.begins(cursor, "<>") || name_follows(String.drop(source, 1n))),
                  _ => connect(parse(Element{at}, Lex.advance(cursor, 1n)), nodes => +next =>
                         prepend(List.append(&2, Node, raw(start, at), nodes),
                                 parse(BendCode{Lex.at(next), depth, False{}, inside}, next))),
                  _ => Lex.select(Parsed, Lex.begins(cursor, "\n"),
                    _ => parse(BendCode{start, depth, True{}, inside}, Lex.advance(cursor, 1n)),
                    _ => Lex.select(Parsed, Lex.begins(cursor, " ") || Lex.begins(cursor, "\t") || Lex.begins(cursor, "\r"),
                      _ => parse(BendCode{start, depth, operand, inside}, Lex.advance(cursor, 1n)),
                      _ => split_tag(source_token(cursor, source), +word => next =>
                             parse(BendCode{start, brace_depth(depth, word), early(word), inside}, next))))))))))
    case Element{+at}:
      Lex.select(Parsed, Lex.begins(cursor, ">"),
        _ => finish_tag("", at, Lex.advance(cursor, 1n), False{}, [], next => parse(Children{""}, next)),
        _ => split_tag(token(cursor, NameChars{}), +name => +next =>
          Lex.select(Parsed, Bool.not(name_follows(name)),
            _ => error(cursor, "Expected an HTML name"),
            _ => Lex.select(Parsed, forbidden_tag(name),
              _ => error(next, "Use a static asset or an existing Bend HTML helper for <" ++ name ++ ">"),
              _ => parse(Attributes{name, at, []}, next)))))
    case Attributes{+name, +start, +fields}:
      +here = spaces(cursor)
      Lex.select(Parsed, Lex.begins(here, "/>"),
        _ => finish_tag(name, start, Lex.advance(here, 2n), True{}, fields, _ => error(here, "Unexpected children")),
        _ => Lex.select(Parsed, Lex.begins(here, ">"),
          _ => finish_tag(name, start, Lex.advance(here, 1n), void_tag(name), fields, next => parse(Children{name}, next)),
          _ => split_tag(token(here, NameChars{}), +key => after_name =>
            +value = spaces(after_name)
            Lex.select(Parsed, Bool.not(name_follows(key)),
              _ => error(here, "Expected an HTML name"),
              _ => Lex.select(Parsed, Lex.begins(value, "="),
                _ =>
                  +body = spaces(Lex.advance(value, 1n))
                  Lex.select(Parsed, Lex.begins(body, "{"),
                    _ =>
                      +begin = Lex.advance(body, 1n)
                      connect(parse(BendCode{Lex.at(begin), 0n, True{}, True{}}, begin), nodes => +next =>
                        parse(Attributes{name, start, attribute_field(key, [Hole{Lex.at(begin), Lex.at(next), False{}, nodes}], fields)}, next)),
                    _ => Lex.select(Parsed, Lex.begins(body, "\"") || Lex.begins(body, "'"),
                      _ => available_quote(Lex.quote(body, False{}, False{}), Lex.at(body), +next =>
                        parse(Attributes{name, start,
                          attribute_field(key, [Static{Nat.add(Lex.at(body), 1n), Nat.sub(Lex.at(next), 1n)}], fields)}, next)),
                      _ => error(body, "Expected a quoted attribute or a Bend expression"))),
                _ => parse(Attributes{name, start, attribute_field(key, [], fields)}, value))))))
    case Children{+name}:
      +at = Lex.at(cursor)
      Lex.select(Parsed, String.is_empty(Lex.text(cursor)), _ => error(cursor, "Expected </" ++ name ++ ">"),
        _ => Lex.select(Parsed, Lex.begins(cursor, "</"),
          _ => Text.choose(Parsed, String.is_empty(name), end_tag("", ("", Lex.advance(cursor, 2n))),
                 end_tag(name, token(Lex.advance(cursor, 2n), NameChars{}))),
          _ => Lex.select(Parsed, Lex.begins(cursor, "<"),
            _ => connect(parse(Element{at}, Lex.advance(cursor, 1n)), child => next =>
                   prepend(child, parse(Children{name}, next))),
            _ => Lex.select(Parsed, Lex.begins(cursor, "{"),
              _ =>
                +explicit = Lex.begins(cursor, "{@")
                +begin = Lex.advance(cursor, Text.choose(Nat, explicit, 2n, 1n))
                connect(parse(BendCode{Lex.at(begin), 0n, True{}, True{}}, begin), code => +next =>
                  prepend([Hole{Lex.at(begin), Lex.at(next), explicit, code}], parse(Children{name}, next))),
              _ =>
                +next = discard(token(cursor, TextChars{}))
                prepend([Static{at, Lex.at(next)}], parse(Children{name}, next))))))
