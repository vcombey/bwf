import Base
import ./Url.bend as Url
import ../http/Text.bend as Text

# This pure module also supplies the predicates in generated contracts.
def bwf_uuid(text: String, +index: U32) -> Bool:
  match text:
    case SNil{}: U32.is_eq(index, 36)
    case SCon{+c, tail}:
      dash = List.contains(~U32, ~U32.is_eq, [8, 13, 18, 23], index)
      U32.is_lt(index, 36) && Text.choose(Bool, dash, Char.is_eq(c, '-'), U32.is_lt(Text.hex_value(c), 16)) &&
        bwf_uuid(tail, U32.add(index, 1))

def bwf_number(text: String) -> U32:
  Result.default(&2, &2, String, U32, Url.parse_u32(text), 4294967295)

def bwf_octet(+s: String) -> Bool:
  Url.magnitude(s) && U32.is_le(bwf_number(s), 255)

def bwf_ipv4(parts: List<&2, String>) -> Bool:
  match parts:
    case [a, b, c, d]: bwf_octet(a) && bwf_octet(b) && bwf_octet(c) && bwf_octet(d)
    case _: False{}

def bwf_month_days(+month: U32, +year: U32) -> U32:
  leap = U32.is_eq(U32.mod(year, 4), 0) &&
    (U32.is_ne(U32.mod(year, 100), 0) || U32.is_eq(U32.mod(year, 400), 0))
  Text.choose(U32, U32.is_eq(month, 2), U32.add(28, Bool.to_u32(leap)),
    Text.choose(U32, List.contains(~U32, ~U32.is_eq, [4, 6, 9, 11], month), 30, 31))

def bwf_date(parts: List<&2, String>) -> Bool:
  match parts:
    case [+y, +m, +d]:
      +year = bwf_number(y)
      +month = bwf_number(m)
      +day = bwf_number(d)
      Nat.is_eq(String.length(y), 4n) && Nat.is_eq(String.length(m), 2n) && Nat.is_eq(String.length(d), 2n) &&
        U32.is_le(year, 9999) && U32.is_ge(month, 1) && U32.is_le(month, 12) &&
        U32.is_ge(day, 1) && U32.is_le(day, bwf_month_days(month, year))
    case _: False{}

def bwf_two(+s: String, max: U32) -> Bool:
  Nat.is_eq(String.length(s), 2n) && U32.is_le(bwf_number(s), max)

def bwf_offset(parts: List<&2, String>) -> Bool:
  match parts:
    case [h, m]: bwf_two(h, 23) && bwf_two(m, 59)
    case _: False{}

def bwf_clock(parts: List<&2, String>) -> Bool:
  match parts:
    case [h, m, s]: bwf_two(h, 23) && bwf_two(m, 59) && bwf_two(s, 59)
    case _: False{}

def bwf_fraction(parts: List<&2, String>) -> Bool:
  match parts:
    case [s]: bwf_clock(String.split(s, ':'))
    case [s, +f]: bwf_clock(String.split(s, ':')) && Bool.not(String.is_empty(f)) && Url.integer_digits(f)
    case _: False{}

def bwf_time(+s: String) -> Bool:
  +utc = String.ends_with(s, "z")
  +length = Nat.sub(String.length(s), Text.choose(Nat, utc, 1n, 6n))
  +suffix = String.drop(s, length)
  zone = utc || ((String.starts_with(suffix, "+") || String.starts_with(suffix, "-")) &&
    bwf_offset(String.split(String.drop(suffix, 1n), ':')))
  zone && bwf_fraction(String.split(String.take(s, length), '.'))

def bwf_datetime(parts: List<&2, String>) -> Bool:
  match parts:
    case [date, time]: bwf_date(String.split(date, '-')) && bwf_time(time)
    case _: False{}

def bwf_chars(s: String, +extra: String) -> Bool:
  match s:
    case SNil{}: True{}
    case SCon{+c, tail}:
      U32.is_lt(Char.to_u32(c), 128) && (Char.is_alpha(c) || Char.is_digit(c) || String.contains(extra, Char.show(c))) &&
        bwf_chars(tail, extra)

def bwf_labels(parts: List<&2, String>) -> Bool:
  match parts:
    case Nil{}: True{}
    case +head <> rest:
      Bool.not(String.is_empty(head) || String.starts_with(head, "-") || String.ends_with(head, "-")) &&
        Nat.is_le(String.length(head), 63n) && bwf_chars(head, "-") && bwf_labels(rest)

def bwf_email(parts: List<&2, String>) -> Bool:
  match parts:
    case [+local, +host]:
      Bool.not(String.is_empty(local) || String.is_empty(host) || String.starts_with(local, ".") ||
        String.ends_with(local, ".") || String.contains(local, "..")) &&
        Nat.is_le(String.length(local), 64n) && Nat.is_le(String.length(host), 253n) &&
        bwf_chars(local, ".!#$%&'*+-/=?^_`{|}~") && bwf_labels(String.split(host, '.'))
    case _: False{}

def bwf_format(kind: String, value: String) -> Bool:
  match kind:
    case "uuid": bwf_uuid(value, 0)
    case "ipv4": bwf_ipv4(String.split(value, '.'))
    case "email": bwf_email(String.split(value, '@'))
    case "date": bwf_date(String.split(value, '-'))
    case "time": bwf_time(String.to_lower(value))
    case "date-time": bwf_datetime(String.split(String.to_lower(value), 't'))
    case _: False{}
