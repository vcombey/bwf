import Base

type Field is Data:
  Field{name: String, value: String}

def choose(-A: Type, yes: Bool, a: A, b: A) -> A:
  match yes:
    case True{}: a
    case False{}: b

def value_or(value: Maybe<&2, String>, fallback: String) -> String:
  match value:
    case None{}: fallback
    case Some{x}: x

def lookup(xs: List<&2, Field>, +name: String) -> Maybe<&2, String>:
  match xs:
    case Nil{}: None{}
    case Field{key, value} <> rest:
      choose(Maybe<&2, String>, String.eq(key, name), Some{value}, lookup(rest, name))

def split_prepend(c: Char, parts: String & String) -> String & String:
  (a, b) = parts
  (SCon{c, a}, b)

def split_first(s: String, +sep: Char) -> String & String:
  match s:
    case SNil{}: ("", "")
    case SCon{+c, +rest}:
      choose(String & String, Char.is_eq(c, sep), ("", rest), split_prepend(c, split_first(rest, sep)))

def utf8_width(+c: U32) -> U32:
  (1 + Bool.to_u32(U32.is_ge(c, 128)) + Bool.to_u32(U32.is_ge(c, 2048)) + Bool.to_u32(U32.is_ge(c, 65536)) : U32)

def count_bytes(s: String, total: U32) -> U32:
  match s:
    case SNil{}: total
    case SCon{c, rest}: count_bytes(rest, U32.add(total, utf8_width(Char.to_u32(c))))

def byte_length(s: String) -> U32:
  count_bytes(s, 0)

def value_or_char(c: Maybe<&2, Char>) -> String:
  match c:
    case None{}: ""
    case Some{x}: Char.show(x)

def hex(n: U32) -> String:
  value_or_char(String.get("0123456789ABCDEF", U32.to_nat(n)))

def percent_byte(+n: U32) -> String:
  "%" ++ hex(U32.div(n, 16)) ++ hex(U32.mod(n, 16))

def encode_widest(small: Bool, +n: U32) -> String:
  match small:
    case True{}: percent_byte((224 + n / 4096 : U32)) ++ percent_byte((128 + n / 64 % 64 : U32)) ++ percent_byte((128 + n % 64 : U32))
    case False{}: percent_byte((240 + n / 262144 : U32)) ++ percent_byte((128 + n / 4096 % 64 : U32)) ++ percent_byte((128 + n / 64 % 64 : U32)) ++ percent_byte((128 + n % 64 : U32))

def encode_wide(small: Bool, +n: U32) -> String:
  match small:
    case True{}: percent_byte((192 + n / 64 : U32)) ++ percent_byte((128 + n % 64 : U32))
    case False{}: encode_widest(U32.is_lt(n, 65536), n)

def encode_width(c: Cmp, +n: U32) -> String:
  match c:
    case LT{}: percent_byte(n)
    case EQ{}: "%C2%80"
    case GT{}: encode_wide(U32.is_lt(n, 2048), n)

def encode_code(+n: U32) -> String:
  encode_width(U32.cmp(n, 128), n)

def encode_safe(safe: Bool, c: Char) -> String:
  match safe:
    case True{}: Char.show(c)
    case False{}: encode_code(Char.to_u32(c))

def encode_char(+c: Char) -> String:
  encode_safe(Char.is_alpha(c) || Char.is_digit(c) || String.contains("-._~", Char.show(c)), c)

def encode(s: String) -> String:
  match s:
    case SNil{}: ""
    case SCon{c, rest}: encode_char(c) ++ encode(rest)

# Strict percent decoding: collect UTF-8 bytes, then validate the scalar stream.
type DecodeState is Data:
  Decoding{pending: U32, code: U32, minimum: U32, output: String}
  Invalid{}

def hex_value(+c: Char) -> U32:
  +n = Char.to_u32(Char.to_lower(c))
  choose(U32, Char.is_digit(c), U32.sub(n, 48), choose(U32, U32.is_ge(n, 97) && U32.is_le(n, 102), U32.sub(n, 87), 256))

def utf8_checked(valid: Bool, n: U32, output: String) -> DecodeState:
  match valid:
    case True{}: Decoding{0, 0, 0, SCon{Chr{n}, output}}
    case False{}: Invalid{}

def utf8_finish(+n: U32, minimum: U32, output: String) -> DecodeState:
  utf8_checked(U32.is_ge(n, minimum) && U32.is_le(n, 1114111) && Bool.not(U32.is_ge(n, 55296) && U32.is_le(n, 57343)), n, output)

def decode_byte(state: DecodeState, +b: U32) -> DecodeState:
  match state:
    case Invalid{}: Invalid{}
    case Decoding{+pending, +code, +minimum, +output}:
      choose(DecodeState, U32.is_eq(pending, 0),
        choose(DecodeState, U32.is_lt(b, 128), Decoding{0, 0, 0, SCon{Chr{b}, output}},
          choose(DecodeState, U32.is_ge(b, 194) && U32.is_le(b, 223), Decoding{1, U32.sub(b, 192), 128, output},
            choose(DecodeState, U32.is_ge(b, 224) && U32.is_le(b, 239), Decoding{2, U32.sub(b, 224), 2048, output},
              choose(DecodeState, U32.is_ge(b, 240) && U32.is_le(b, 244), Decoding{3, U32.sub(b, 240), 65536, output}, Invalid{})))),
        choose(DecodeState, U32.is_ge(b, 128) && U32.is_le(b, 191),
          choose(DecodeState, U32.is_eq(pending, 1), utf8_finish(U32.add(U32.mul(code, 64), U32.sub(b, 128)), minimum, output),
            Decoding{U32.sub(pending, 1), U32.add(U32.mul(code, 64), U32.sub(b, 128)), minimum, output}), Invalid{}))

def decode_literal(state: DecodeState, c: Char) -> DecodeState:
  match state:
    case Invalid{}: Invalid{}
    case Decoding{pending, code, minimum, output}:
      choose(DecodeState, U32.is_eq(pending, 0), Decoding{0, 0, 0, SCon{c, output}}, Invalid{})

def decode_done(state: DecodeState) -> Result<&2, &2, String, String>:
  match state:
    case Invalid{}: Fail{"Invalid URL encoding"}
    case Decoding{pending, code, minimum, output}:
      choose(Result<&2, &2, String, String>, U32.is_eq(pending, 0), Done{String.reverse(output)}, Fail{"Truncated UTF-8"})

def decode_go(s: String, +form: Bool, state: DecodeState) -> Result<&2, &2, String, String>:
  match s:
    case SNil{}: decode_done(state)
    case SCon{'%', SCon{a, SCon{b, rest}}}:
      +x = hex_value(a)
      +y = hex_value(b)
      decode_go(rest, form, choose(DecodeState, U32.is_lt(x, 16) && U32.is_lt(y, 16), decode_byte(state, U32.add(U32.mul(x, 16), y)), Invalid{}))
    case SCon{'%', rest}: Fail{"Truncated percent escape"}
    case SCon{'+', rest}: decode_go(rest, form, decode_literal(state, choose(Char, form, ' ', '+')))
    case SCon{c, rest}: decode_go(rest, form, decode_literal(state, c))

def decode(s: String, form: Bool) -> Result<&2, &2, String, String>:
  decode_go(s, form, Decoding{0, 0, 0, ""})

def parse_field(parts: String & String) -> Result<&2, &2, String, Field>:
  (key, value) = parts
  do Result<&2, &2, String, Field>:
    k : String <- decode(key, True{})
    v : String <- decode(value, True{})
    return Field{k, v}

# Keep a bounded stack for long URL-encoded fields. Split before decoding so
# percent-encoded separators remain part of the name or value.
def form_fields(s: String, key: Maybe<&2, String>, part: String, fields: List<&2, Sigma<&2, &2, String, _ => String>>) -> List<&2, Sigma<&2, &2, String, _ => String>>:
  match s key:
    case SNil{} None{}: (String.reverse(part), "") <> fields
    case SNil{} Some{name}: (name, String.reverse(part)) <> fields
    case SCon{'&', rest} None{}: form_fields(rest, None{}, "", (String.reverse(part), "") <> fields)
    case SCon{'&', rest} Some{name}: form_fields(rest, None{}, "", (name, String.reverse(part)) <> fields)
    case SCon{'=', rest} None{}: form_fields(rest, Some{String.reverse(part)}, "", fields)
    case SCon{c, rest} name: form_fields(rest, name, SCon{c, part}, fields)

def parse_fields(xs: List<&2, Sigma<&2, &2, String, _ => String>>, parsed: Result<&2, &2, String, List<&2, Field>>) -> Result<&2, &2, String, List<&2, Field>>:
  match xs parsed:
    case _ Fail{message}: Fail{message}
    case Nil{} Done{fields}: Done{fields}
    case (key, raw) <> rest Done{fields}:
      parse_fields(rest, do Result<&2, &2, String, List<&2, Field>>:
        field : Field <- parse_field((key, raw))
        return field <> fields)

def form(s: String) -> Result<&2, &2, String, List<&2, Field>>:
  match s:
    case SNil{}: Done{[]}
    case SCon{c, t}: parse_fields(form_fields(SCon{c, t}, None{}, "", []), Done{[]})
