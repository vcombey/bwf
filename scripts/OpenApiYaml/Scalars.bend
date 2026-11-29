import Base
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def digits(value: String) -> Bool:
  match value:
    case SNil{}: False{}
    case SCon{head, tail}: Char.is_digit(head) && List.all(~&2, ~Char, ~Char.is_digit, String.to_list(tail))

def skip_zeroes(value: String) -> String:
  match value:
    case SCon{'0', rest}: skip_zeroes(rest)
    case _: value

def whole(value: String) -> String:
  +part = skip_zeroes(value)
  Text.choose(String, String.is_empty(part), "0", part)

def numeral_children(+base: Nat, hex: String, count: Nat, accumulated: Nat) -> Maybe<&2, String>:
  match hex:
    case SNil{}: Text.choose(Maybe<&2, String>, Nat.is_eq(count, 0n), None{}, Some{Nat.show(accumulated)})
    case SCon{char, rest}:
      +digit = U32.to_nat(Text.hex_value(char))
      Lex.select(Maybe<&2, String>, Nat.is_lt(digit, base),
        _ => numeral_children(base, rest, Nat.add(count, 1n), Nat.add(Nat.mul(accumulated, base), digit)),
        _ => None{})

def decimal_core(+word: String, prefix: String) -> Maybe<&2, String>:
  Lex.select(Maybe<&2, String>, digits(word),
    _ => Some{prefix ++ whole(word)}, _ => None{})

def integer(+word: String) -> Maybe<&2, String>:
  match word:
    case SCon{'+', rest}: decimal_core(rest, "")
    case SCon{'-', rest}: decimal_core(rest, "-")
    case SCon{'0', SCon{'o', rest}}: numeral_children(8n, rest, 0n, 0n)
    case SCon{'0', SCon{'x', rest}}: numeral_children(16n, rest, 0n, 0n)
    case _: decimal_core(word, "")

def empty_or_digits(+value: String) -> Bool:
  String.is_empty(value) || digits(value)

def fraction(items: List<&2, String>) -> Maybe<&2, String>:
  match items:
    case +integral <> Nil{}: decimal_core(integral, "")
    case +integral <> +after_dot <> Nil{}:
      +fractional = Text.choose(String, String.is_empty(after_dot), "0", after_dot)
      Lex.select(Maybe<&2, String>, empty_or_digits(integral) && empty_or_digits(after_dot) &&
        Bool.not(String.is_empty(integral) && String.is_empty(after_dot)),
        _ => Some{whole(integral) ++ "." ++ fractional}, _ => None{})
    case _: None{}

def scientific(mantissa: Maybe<&2, String>, exponent: Maybe<&2, String>) -> Maybe<&2, String>:
  match mantissa exponent:
    case Some{mant} Some{power}: Some{mant ++ "e" ++ power}
    case _ _: None{}

def fixed_decimal(number: Maybe<&2, String>) -> Maybe<&2, String>:
  match number:
    case None{}: None{}
    case Some{+text}: Some{Text.choose(String, String.contains(text, "."), text, text ++ ".0")}

def power(word: String) -> Maybe<&2, String>:
  match word:
    case SCon{'+', value}: decimal_core(value, "")
    case SCon{'-', value}: decimal_core(value, "-")
    case _: decimal_core(word, "")

def floating(items: List<&2, String>) -> Maybe<&2, String>:
  match items:
    case decimal <> Nil{}: fixed_decimal(fraction(String.split(decimal, '.')))
    case decimal <> exponent <> Nil{}: scientific(fraction(String.split(decimal, '.')), power(exponent))
    case _: None{}

def signed(number: Maybe<&2, String>) -> Maybe<&2, String>:
  match number:
    case None{}: None{}
    case Some{value}: Some{"-" ++ value}

def normalize_float(word: String) -> Maybe<&2, String>:
  match word:
    case SCon{'+', rest}: floating(String.split(String.to_lower(rest), 'e'))
    case SCon{'-', rest}: signed(floating(String.split(String.to_lower(rest), 'e')))
    case _: floating(String.split(String.to_lower(word), 'e'))

def numeral(number: Maybe<&2, String>, fallback: Json.Json) -> Json.Json:
  match number:
    case Some{canonical}: Json.Number{canonical}
    case None{}: fallback

def yaml_null(token: String) -> Bool:
  List.contains(~String, ~String.eq, ["", "~", "null", "Null", "NULL"], token)

def implicit(+token: String, +lower: String) -> Json.Json:
  Lex.select(Json.Json, String.eq(token, "<<"), _ => Json.Obj{[("merge", Json.Boolean{True{}})]},
    _ => Lex.select(Json.Json, yaml_null(token), _ => Json.Null{},
      _ => Lex.select(Json.Json, String.eq(lower, "true"), _ => Json.Boolean{True{}},
        _ => Lex.select(Json.Json, String.eq(lower, "false"), _ => Json.Boolean{False{}},
          _ => numeral(integer(token), numeral(normalize_float(token), Json.Str{token}))))))

def checked_number(number: Maybe<&2, String>, label: String) -> Result<&2, &2, String, Json.Json>:
  match number:
    case Some{canonical}: Done{Json.Number{canonical}}
    case None{}: Fail{"Invalid explicit YAML " ++ label}

def explicit_bool(value: String) -> Result<&2, &2, String, Json.Json>:
  match value:
    case "yes": Done{Json.Boolean{True{}}}
    case "true": Done{Json.Boolean{True{}}}
    case "on": Done{Json.Boolean{True{}}}
    case "no": Done{Json.Boolean{False{}}}
    case "false": Done{Json.Boolean{False{}}}
    case "off": Done{Json.Boolean{False{}}}
    case _: Fail{"Invalid explicit YAML boolean"}

def explicit_float(+value: String, lower: String) -> Result<&2, &2, String, Json.Json>:
  match lower:
    case ".inf": Done{Json.Number{"Infinity"}}
    case "+.inf": Done{Json.Number{"Infinity"}}
    case "-.inf": Done{Json.Number{"-Infinity"}}
    case ".nan": Done{Json.Number{"NaN"}}
    case _: checked_number(normalize_float(value), "float")

def tagged_value(tag: String, original: String, +value: String, plain: Bool) -> Result<&2, &2, String, Json.Json>:
  match tag:
    case "":
      Done{Text.choose(Json.Json, plain, implicit(value, String.to_lower(value)), Json.Str{value})}
    case "!": Done{Text.choose(Json.Json, plain, implicit(value, String.to_lower(value)), Json.Str{value})}
    case "str": Done{Json.Str{value}}
    case "null": Done{Json.Null{}}
    case "bool": explicit_bool(String.to_lower(value))
    case "int": checked_number(integer(value), "integer")
    case "float": explicit_float(value, String.to_lower(value))
    case "merge": Done{Json.Obj{[("merge", Json.Boolean{True{}})]}}
    case "timestamp": Done{Json.Obj{[("timestamp", Json.Str{value})]}}
    case "binary": Done{Json.Obj{[("binary", Json.Str{value})]}}
    case _: Fail{"Unsupported OpenAPI YAML tag " ++ original}

def tagged(+tag: String, value: String, plain: Bool) -> Result<&2, &2, String, Json.Json>:
  safe = Text.choose(String, String.starts_with(tag, "tag:yaml.org,2002:"), String.drop(tag, 18n),
    Text.choose(String, String.is_empty(tag) || String.eq(tag, "!"), "", "?"))
  tagged_value(safe, tag, value, plain)
