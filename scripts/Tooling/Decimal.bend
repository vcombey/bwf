import Base
import ./Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

# Step a signed decimal bound without expanding the number into a unary Nat.
def carry(digits: String, +up: Bool) -> String:
  match digits:
    case SNil{}: Text.choose(String, up, "1", "")
    case SCon{+c, +rest}:
      +n = Char.to_u32(c)
      Lex.select(String, up, _ =>
        Lex.select(String, Char.is_eq(c, '9'), _ => SCon{'0', carry(rest, up)}, _ => SCon{Chr{U32.add(n, 1)}, rest}),
        _ => Lex.select(String, Char.is_eq(c, '0'), _ => SCon{'9', carry(rest, up)}, _ => SCon{Chr{U32.sub(n, 1)}, rest}))

def digits(text: String) -> String:
  match text:
    case SCon{'0', +tail}: Text.choose(String, String.is_empty(tail), "0", tail)
    case _: text

def step(value: String, +up: Bool) -> String:
  match value:
    case "-1": Text.choose(String, up, "0", "-2")
    case "0": Text.choose(String, up, "1", "-1")
    case SCon{'-', rest}: "-" ++ digits(String.reverse(carry(String.reverse(rest), Bool.not(up))))
    case _: digits(String.reverse(carry(String.reverse(value), up)))

def significant(text: String) -> String:
  match text:
    case SCon{'0', rest}: significant(rest)
    case _: text

def power(text: String) -> String:
  match text:
    case SCon{'-', tail}:
      +n = significant(tail)
      Text.choose(String, String.is_empty(n), "0", "-" ++ n)
    case SCon{'+', tail}: power(tail)
    case _:
      +n = significant(text)
      Text.choose(String, String.is_empty(n), "0", n)

def adjust(n: Nat, exp: String, +up: Bool) -> String:
  match n:
    case 0n: exp
    case 1n+rest: adjust(rest, step(exp, up), up)

def scaled(parts: String & String, exponent: String) -> String:
  (whole, +fraction) = parts
  +raw = significant(whole ++ fraction)
  +trimmed = String.reverse(significant(String.reverse(raw)))
  +zeros = Nat.sub(String.length(raw), String.length(trimmed))
  +decimal = String.length(fraction)
  Lex.select(String, String.is_empty(trimmed), _ => "0", _ =>
    trimmed ++ "e" ++ adjust(Nat.sub(zeros, decimal),
      adjust(Nat.sub(decimal, zeros), power(exponent), False{}), True{}))

def with_exponent(pieces: String & String) -> String:
  (mantissa, exponent) = pieces
  scaled(Text.split_first(mantissa, '.'), exponent)

def unsigned(text: String) -> String:
  with_exponent(Text.split_first(String.to_lower(text), 'e'))

# Compare parsed JSON numbers without rounding or expanding a large exponent.
def canonical(text: String) -> String:
  match text:
    case SCon{'-', rest}:
      +value = unsigned(rest)
      Text.choose(String, String.eq(value, "0"), value, "-" ++ value)
    case _: unsigned(text)
