import Base
import ./Text.bend as Text

type Representation is Data:
  Html{}
  Json{}

type Range is Data:
  Range{media: String, charset: Bool, weight: U32}

type Score is Data:
  Score{specificity: U32, weight: U32}

type Parameters is Data:
  Parameters{charset: Bool, weight: Maybe<&2, U32>}

def save_item(boundary: Bool, item: String, items: List<&2, String>) -> List<&2, String>:
  match boundary:
    case True{}: String.reverse(item) <> items
    case False{}: items

# A comma or semicolon inside a quoted parameter is part of its value.
def split_at(raw: String, +separator: Char, +quoted: Bool, +escaped: Bool, +item: String, +items: List<&2, String>) -> List<&2, String>:
  match raw:
    case SNil{}: List.reverse(&2, String, String.reverse(item) <> items)
    case SCon{+c, rest}:
      +boundary = Bool.not(quoted) && Char.is_eq(c, separator)
      +unescaped = Bool.not(escaped)
      toggle = unescaped && Char.is_eq(c, '"')
      next_quote = Text.choose(Bool, toggle, Bool.not(quoted), quoted)
      next_escape = quoted && unescaped && Char.is_eq(c, '\\')
      split_at(rest, separator, next_quote, next_escape,
        Text.choose(String, boundary, "", SCon{c, item}),
        save_item(boundary, item, items))

def split(raw: String, separator: Char) -> List<&2, String>:
  split_at(raw, separator, False{}, False{}, "", [])

def thousandths(raw: String, places: U32, total: U32) -> Maybe<&2, U32>:
  match raw:
    case SNil{}: Some{total}
    case SCon{c, rest}:
      +digit = U32.sub(Char.to_u32(c), 48)
      +width = places
      Text.choose(Maybe<&2, U32>, U32.is_lt(digit, 10) && U32.is_gt(width, 0),
        thousandths(rest, U32.div(width, 10), U32.add(total, U32.mul(digit, width))), None{})

def weight(parts: String & String) -> Maybe<&2, U32>:
  match parts:
    case ("0", fraction): thousandths(fraction, 100, 0)
    case ("1", fraction): Text.choose(Maybe<&2, U32>,
      U32.is_eq(Maybe.default(&2, U32, thousandths(fraction, 100, 0), 1001), 0), Some{1000}, None{})
    case _: None{}

def parameter(key: String, +value: String, state: Parameters) -> Maybe<&2, Parameters>:
  match key state:
    case "q" Parameters{charset, None{}}:
      Maybe.map(&2, U32, Parameters, n => Parameters{charset, Some{n}}, weight(Text.split_first(value, '.')))
    case "charset" Parameters{False{}, prior}:
      Text.choose(Maybe<&2, Parameters>, String.eq(value, "utf-8") || String.eq(value, "\"utf-8\""), Some{Parameters{True{}, prior}}, None{})
    case _ _: None{}

def parameter_field(parts: String & String, state: Parameters) -> Maybe<&2, Parameters>:
  (name, value) = parts
  parameter(String.to_lower(String.trim(name)), String.to_lower(String.trim(value)), state)

def range_params(xs: List<&2, String>, +media: String, state: Maybe<&2, Parameters>) -> Maybe<&2, Range>:
  match xs state:
    case Nil{} Some{Parameters{charset, q}}: Some{Range{media, charset, Maybe.default(&2, U32, q, 1000)}}
    case field <> rest Some{params}: range_params(rest, media, parameter_field(Text.split_first(field, '='), params))
    case _ None{}: None{}

def range(segments: List<&2, String>) -> Maybe<&2, Range>:
  match segments:
    case media <> params: range_params(params, String.to_lower(String.trim(media)), Some{Parameters{False{}, None{}}})
    case Nil{}: None{}

def include(value: Maybe<&2, Range>, tail: List<&2, Range>) -> List<&2, Range>:
  match value:
    case Some{item}: item <> tail
    case None{}: tail

def ranges(parts: List<&2, String>) -> List<&2, Range>:
  match parts:
    case Nil{}: []
    case part <> rest: include(range(split(part, ';')), ranges(rest))

def values(headers: List<&2, Text.Field>) -> List<&2, String>:
  match headers:
    case Nil{}: []
    case Text.Field{name, value} <> rest:
      +tail = values(rest)
      Text.choose(List<&2, String>, String.eq(String.to_lower(name), "accept"), value <> tail, tail)

def media_score(+media: String, +exact: String, group: String) -> U32:
  Text.choose(U32, String.eq(media, exact), 5,
    Text.choose(U32, String.eq(media, group), 3, Bool.to_u32(String.eq(media, "*/*"))))

def match_range(item: Range, media: String, group: String) -> Score:
  Range{key, charset, q} = item
  +specificity = media_score(key, media, group)
  Text.choose(Score, U32.is_eq(specificity, 0), Score{0, 0}, Score{U32.add(specificity, Bool.to_u32(charset)), q})

def most_specific(+left: Score, +right: Score) -> Score:
  Score{+a, +qa} = left
  Score{+b, +qb} = right
  Text.choose(Score, U32.is_gt(a, b) || U32.is_eq(a, b) && U32.is_ge(qa, qb), left, right)

def score(xs: List<&2, Range>, +media: String, +group: String, best: Score) -> Score:
  match xs:
    case Nil{}: best
    case item <> rest: score(rest, media, group, most_specific(best, match_range(item, media, group)))

def select(html: Score, json: Score) -> Maybe<&2, Representation>:
  Score{specificity, +a} = html
  Score{other, +b} = json
  Text.choose(Maybe<&2, Representation>, U32.is_eq(a, 0) && U32.is_eq(b, 0), None{},
    Text.choose(Maybe<&2, Representation>, U32.is_gt(b, a) || U32.is_eq(a, b) && U32.is_gt(other, specificity),
      Some{Json{}}, Some{Html{}}))

def preferred_fields(requested: List<&2, String>) -> Maybe<&2, Representation>:
  match requested:
    case Nil{}: Some{Html{}}
    case fields:
      +items = ranges(split(String.join(fields, ","), ','))
      select(score(items, "text/html", "text/*", Score{0, 0}), score(items, "application/json", "application/*", Score{0, 0}))

def preferred(headers: List<&2, Text.Field>) -> Maybe<&2, Representation>:
  preferred_fields(values(headers))

def positive(value: Score) -> Bool:
  Score{_, q} = value
  U32.is_gt(q, 0)

def allows_plain(headers: List<&2, Text.Field>) -> Bool:
  items = ranges(split(String.join(values(headers), ","), ','))
  positive(score(items, "text/plain", "text/*", Score{0, 0}))
