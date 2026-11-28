import Base
import ./Url.bend as Url
import ../json/Json.bend as Json

# JSON Schema integers include fractional and exponent spellings with integral value.
def significant(s: String) -> String:
  match s:
    case SCon{'0', rest}: significant(rest)
    case rest: rest

def match_tail(prefix: String, tail: String) -> Result<&2, &2, String, String>:
  match tail:
    case SNil{}: Done{prefix}
    case _: Fail{"Expected an integral JSON number"}

def trim_fraction(+digits: String, count: Nat) -> Result<&2, &2, String, String>:
  +keep = Nat.sub(String.length(digits), count)
  match_tail(String.take(digits, keep), significant(String.drop(digits, keep)))

def shift_right(digits: String, fraction: Nat, power: Nat, append: Bool) -> Result<&2, &2, String, String>:
  match append:
    case True{}: Done{digits ++ String.repeat("0", Nat.sub(power, fraction))}
    case False{}: trim_fraction(digits, Nat.sub(fraction, power))

def shift(digits: String, +fraction: Nat, negative: Bool, +power: Nat) -> Result<&2, &2, String, String>:
  match negative:
    case True{}: trim_fraction(digits, Nat.add(fraction, power))
    case False{}:
      shift_right(digits, fraction, power, Nat.is_le(fraction, power))

def bounded(ok: Bool, digits: String, fraction: Nat, negative: Bool, power: U32) -> Result<&2, &2, String, String>:
  match ok:
    case False{}: Fail{"JSON integer exponent exceeds the significant digits or expansion limit"}
    case True{}: shift(digits, fraction, negative, U32.to_nat(power))

# Check the exponent in machine arithmetic before expanding it to a unary Nat.
def within_limit(negative: Bool, digits: Nat, fraction: Nat, +power: U32) -> Bool:
  match negative:
    case True{}: U32.is_le(power, U32.from_nat(digits))
    case False{}: U32.is_le(power, 4096) || U32.is_le(U32.sub(power, 4096), U32.from_nat(fraction))

def nonzero_exponent(+digits: String, +fraction: Nat, +negative: Bool, exponent: String) -> Result<&2, &2, String, String>:
  do Result<&2, &2, String, String>:
    +power : U32 <- Url.parse_u32(exponent)
    bounded(within_limit(negative, String.length(digits), fraction, power), digits, fraction, negative, power)

def exponent(digits: String, fraction: Nat, negative: Bool, raw: String) -> Result<&2, &2, String, String>:
  match raw:
    case SNil{}: shift(digits, fraction, negative, 0n)
    case SCon{c, tail}: nonzero_exponent(digits, fraction, negative, SCon{c, tail})

def parts(digits: String, fraction: Nat, power: String) -> Result<&2, &2, String, String>:
  match digits power:
    case SNil{} _: Done{"0"}
    case d SCon{'-', e}: exponent(d, fraction, True{}, significant(e))
    case d SCon{'+', e}: exponent(d, fraction, False{}, significant(e))
    case d e: exponent(d, fraction, False{}, significant(e))

def mantissa(pieces: List<&2, String>, power: String) -> Result<&2, &2, String, String>:
  match pieces:
    case whole <> Nil{}: parts(significant(whole), 0n, power)
    case whole <> +frac <> Nil{}: parts(significant(whole ++ frac), String.length(frac), power)
    case _: Fail{"Invalid JSON mantissa"}

def decimal(pieces: List<&2, String>) -> Result<&2, &2, String, String>:
  match pieces:
    case m <> Nil{}: mantissa(String.split(m, '.'), "")
    case m <> power <> Nil{}: mantissa(String.split(m, '.'), power)
    case _: Fail{"Invalid JSON exponent"}

def signed(s: String) -> String:
  match s:
    case "0": "0"
    case other: "-" ++ other

def normalize_valid(s: String) -> Result<&2, &2, String, String>:
  match s:
    case SCon{'-', rest}: Result.map(&2, &2, String, String, String, signed, decimal(String.split(String.to_lower(rest), 'e')))
    case other: decimal(String.split(String.to_lower(other), 'e'))

def validate(valid: Bool, s: String) -> Result<&2, &2, String, String>:
  match valid:
    case True{}: normalize_valid(s)
    case False{}: Fail{"Invalid JSON number"}

def normalize(s: String) -> Result<&2, &2, String, String>:
  +value = s
  validate(Json.number_valid(value, 0), value)
