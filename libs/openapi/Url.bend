import Base
import ../http/Text.bend as Text

def Proof(valid: Bool) -> Data:
  match valid:
    case True{}: Unit
    case False{}: Empty

def witness(valid: Bool) -> Maybe<&2, Proof(valid)>:
  match valid:
    case True{}: Some{Unit{}}
    case False{}: None{}

# Match the common OpenAPI slug pattern ^[a-z0-9]+(-[a-z0-9]+)*$.
def slug_chars(s: String, after_letter: Bool) -> Bool:
  match s:
    case SNil{}: after_letter
    case SCon{'-', tail}: after_letter && slug_chars(tail, False{})
    case SCon{+c, tail}: (Char.is_lower(c) || Char.is_digit(c)) && slug_chars(tail, True{})

def append(+query: String, key: String, raw: String) -> String:
  separator = Text.choose(String, String.is_empty(query), "?", "&")
  query ++ separator ++ Text.encode(key) ++ "=" ++ Text.encode(raw)

def optional(-A: Data, encode: A -> String, query: String, key: String, value: Maybe<&2, A>) -> String:
  match value:
    case None{}: query
    case Some{x}: append(query, key, encode(x))

def string(value: String) -> String:
  value

def boolean(value: Bool) -> String:
  match value:
    case True{}: "true"
    case False{}: "false"

def parse_string(value: String) -> Result<&2, &2, String, String>:
  Done{value}

def parse_bool(value: String) -> Result<&2, &2, String, Bool>:
  match value:
    case "true": Done{True{}}
    case "false": Done{False{}}
    case _: Fail{"Expected a boolean"}

def digits(rest: String, +acc: U32) -> Result<&2, &2, String, U32>:
  match rest:
    case SNil{}: Done{acc}
    case SCon{+c, tail}:
      +digit = U32.sub(Char.to_u32(c), 48)
      valid = Char.is_digit(c) && (U32.is_lt(acc, 429496729) || (U32.is_eq(acc, 429496729) && U32.is_le(digit, 5)))
      Text.choose(Result<&2, &2, String, U32>, valid, digits(tail, U32.add(U32.mul(acc, 10), digit)), Fail{"Expected a U32"})

def parse_u32(s: String) -> Result<&2, &2, String, U32>:
  match s:
    case SNil{}: Fail{"Missing integer"}
    case SCon{c, tail}: digits(SCon{c, tail}, 0)

def required(-A: Data, decode: String -> Result<&2, &2, String, A>, +key: String, value: Maybe<&2, String>) -> Result<&2, &2, String, A>:
  match value:
    case None{}: Fail{"Missing " ++ key}
    case Some{x}: decode(x)

def read_optional(-A: Data, decode: String -> Result<&2, &2, String, A>, value: Maybe<&2, String>) -> Result<&2, &2, String, Maybe<&2, A>>:
  match value:
    case None{}: Done{None{}}
    case Some{x}:
      do Result<&2, &2, String, Maybe<&2, A>>:
        v : A <- decode(x)
        return Some{v}

def merge_value(matches: Bool, value: String, rest: Result<&2, &2, String, Maybe<&2, String>>) -> Result<&2, &2, String, Maybe<&2, String>>:
  match matches rest:
    case False{} result: result
    case True{} Done{None{}}: Done{Some{value}}
    case True{} _: Fail{"Duplicate scalar parameter"}

def unique(fields: List<&2, Text.Field>, +key: String) -> Result<&2, &2, String, Maybe<&2, String>>:
  match fields:
    case Nil{}: Done{None{}}
    case Text.Field{name, value} <> rest:
      merge_value(String.eq(name, key), value, unique(rest, key))

def known(fields: List<&2, Text.Field>, +names: List<&2, String>) -> Result<&2, &2, String, Unit>:
  match fields:
    case Nil{}: Done{Unit{}}
    case Text.Field{+name, _} <> rest:
      Text.choose(Result<&2, &2, String, Unit>, List.contains(~String, ~String.eq, names, name),
        known(rest, names), Fail{"Unknown form field " ++ name})

def usable_segment(+value: String) -> Bool:
  Bool.not(String.is_empty(value) || String.eq(value, ".") || String.eq(value, ".."))

# JSON decimal integers are kept as text when a U32 cannot represent their domain.
def integer_digits(s: String) -> Bool:
  match s:
    case SNil{}: True{}
    case SCon{c, rest}: Char.is_digit(c) && integer_digits(rest)

def magnitude(s: String) -> Bool:
  match s:
    case "0": True{}
    case SCon{+c, rest}: Char.is_digit(c) && Bool.not(Char.is_eq(c, '0')) && integer_digits(rest)
    case _: False{}

def integer(s: String) -> Bool:
  match s:
    case SCon{'-', rest}: magnitude(rest)
    case other: magnitude(other)

def magnitude_le(+a: String, +b: String) -> Bool:
  +la = String.length(a)
  +lb = String.length(b)
  Nat.is_lt(la, lb) || (Nat.is_eq(la, lb) && String.is_le(a, b))

def integer_le(a: String, b: String) -> Bool:
  match a b:
    case SCon{'-', x} SCon{'-', y}: magnitude_le(y, x)
    case SCon{'-', _} _: True{}
    case x SCon{'-', y}: String.eq(x, "0") && String.eq(y, "0")
    case x y: magnitude_le(x, y)
