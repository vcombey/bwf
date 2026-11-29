# HTML named character references from the HTML Standard, indexed by first letter in entities.json.
import Base
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def slice(+text: String, begin: Nat, +size: Nat) -> String:
  String.take(String.drop(text, begin), size)

def numeric(+code: U32) -> String:
  # HTML numeric character-reference replacement table for Windows-1252.
  +control : String = "€\u{81}‚ƒ„…†‡ˆ‰Š‹Œ\u{8d}Ž\u{8f}\u{90}‘’“”•–—˜™š›œ\u{9d}žŸ"
  forbidden = (U32.is_gt(code, 0) && U32.is_lt(code, 9)) || U32.is_eq(code, 11) ||
    (U32.is_ge(code, 14) && U32.is_le(code, 31)) || U32.is_eq(code, 127) ||
    (U32.is_ge(code, 64976) && U32.is_le(code, 65007)) || U32.is_ge(U32.mod(code, 65536), 65534)
  Lex.select(String, U32.is_eq(code, 0) || U32.is_gt(code, 1114111) || (U32.is_ge(code, 55296) && U32.is_le(code, 57343)),
    _ => "�", _ => Lex.select(String, U32.is_ge(code, 128) && U32.is_le(code, 159),
      _ => slice(control, U32.to_nat(U32.sub(code, 128)), 1n), _ => Text.choose(String, forbidden, "", Char.show(Chr{code}))))

type Ref is Data:
  Ref{value: String, rest: String}

def digits(source: String, +base: U32, +value: U32) -> Ref:
  match source:
    case SNil{}: Ref{numeric(value), ""}
    case SCon{';', rest}: Ref{numeric(value), rest}
    case SCon{+c, +tail}:
      +digit = Text.hex_value(c)
      Lex.select(Ref, U32.is_lt(digit, base), _ =>
        digits(tail, base, Text.choose(U32, U32.is_gt(value, 1114111), 1114112, U32.add(U32.mul(value, base), digit))),
        _ => Ref{numeric(value), SCon{c, tail}})

def numeric_ref(source: String, +base: U32, fallback: String) -> Ref:
  match source:
    case SNil{}: Ref{"&", fallback}
    case SCon{+c, +rest}:
      Lex.select(Ref, U32.is_lt(Text.hex_value(c), base), _ => digits(rest, base, Text.hex_value(c)), _ => Ref{"&", fallback})

def found(value: Maybe<&2, Json.Json>, +rest: String, previous: Ref) -> Ref:
  match value:
    case Some{Json.Str{chars}}: Ref{chars, rest}
    case _: previous

def named(source: String, +name: String, +group: Json.Json, +last: Ref) -> Ref:
  match source:
    case SNil{}: last
    case SCon{';', +rest}: found(Json.field(group, name ++ ";"), rest, last)
    case SCon{+c, +rest}:
      +next = name ++ Char.show(c)
      Lex.select(Ref, Char.is_alpha(c) || Char.is_digit(c), _ =>
        named(rest, next, group, found(Json.field(group, next), rest, last)), _ => last)

def named_group(group: Maybe<&2, Json.Json>, +source: String) -> Ref:
  match group:
    case Some{entries}: named(source, "", entries, Ref{"&", source})
    case None{}: Ref{"&", source}

def reference(+source: String, index: Json.Json) -> Ref:
  match source:
    case SCon{'#', SCon{'x', tail}}: numeric_ref(tail, 16, source)
    case SCon{'#', SCon{'X', tail}}: numeric_ref(tail, 16, source)
    case SCon{'#', tail}: numeric_ref(tail, 10, source)
    case SCon{c, _}: named_group(Json.field(index, Char.show(c)), source)
    case SNil{}: Ref{"&", ""}

@unsafe
def decode(text: String, +index: Json.Json) -> String:
  match text:
    case SNil{}: ""
    case SCon{'&', rest}:
      decoded(reference(rest, index), index)
    case SCon{c, rest}: SCon{c, decode(rest, index)}

def decoded(ref: Ref, index: Json.Json) -> String:
  match ref:
    case Ref{value, tail}: value ++ decode(tail, index)
