import Base
import ../OpenApiCode/SchemaGraph.bend as Graph
import ../OpenApiCode/Schema.bend as S
import ../OpenApiCode/Domain.bend as D
import ../Tooling/Names.bend as Names
import ../Tooling/Document.bend as Doc
import ../Tooling/JsonEqual.bend as Equal
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def kind(value: Json.Json) -> Json.Json:
  Json.Obj{[("type", value)]}

def wire(value: String) -> String:
  match value:
    case "object": "Obj"
    case "array": "Arr"
    case "string": "Str"
    case "integer": "Number"
    case "number": "Number"
    case "boolean": "Boolean"
    case _: ""

def shape(raw: Json.Json, doc: Json.Json, legacy: Bool) -> Graph.Output:
  do Result<&2, &2, String, Json.Json>:
    node : Graph.Node <- Graph.schema(raw, doc, legacy, [])
    return Graph.value(node)

def arm(key: String, raw: Json.Json, suffix: String) -> Json.Json:
  Json.Arr{[Json.Str{key}, raw, Json.Str{suffix}]}

def result(key: Json.Json, arms: List<&2, Json.Json>) -> Json.Json:
  Json.Arr{[key, Json.Arr{arms}]}

def flat_end(+rows: List<&2, Json.Json>, +nulls: Nat, one: Bool) -> Graph.Output:
  +add = Nat.is_eq(nulls, 1n) || (Bool.not(one) && Nat.is_lt(0n, nulls))
  +arms = List.reverse(&2, Json.Json, Text.choose(List<&2, Json.Json>, add, arm("Null", kind(Json.Str{"null"}), "Null") <> rows, rows))
  D.result(Json.Json, Bool.not(List.is_empty(&2, Json.Json, arms)), result(Json.Null{}, arms), "Empty JSON type union")

type Flat is Data:
  Flat{rows: List<&2, Json.Json>, wires: List<&2, String>, nulls: Nat}

def branch(nullable: S.Nullable, raw: Json.Json, original: Json.Json, state: Flat) -> Result<&2, &2, String, Flat>:
  S.Nullable{allows, +inner} = nullable
  Flat{+rows, +seen, count} = state
  +nulls = Nat.add(count, Text.choose(Nat, allows, 1n, 0n))
  +label = wire(Doc.text(Doc.get(inner, "type")))
  +choice = Text.choose(Json.Json, Equal.equal(inner, original), raw, inner)
  Lex.select(Result<&2, &2, String, Flat>, S.null_type(inner), _ => Done{Flat{rows, seen, Nat.add(nulls, 1n)}}, _ =>
    D.result(Flat, Bool.not(String.is_empty(label) || D.includes(seen, label)), Flat{arm(label, choice, label) <> rows, label <> seen, nulls},
      "Union has overlapping or unresolved JSON wire types"))

def flat(xs: List<&2, Json.Json>, +doc: Json.Json, +legacy: Bool, +one: Bool, state: Flat) -> Graph.Output:
  match xs:
    case Nil{}:
      Flat{rows, _, n} = state
      flat_end(rows, n, one)
    case +raw <> rest:
      do Result<&2, &2, String, Json.Json>:
        +value : Json.Json <- shape(raw, doc, legacy)
        next : Flat <- branch(S.nullable(value), raw, value, state)
        flat(rest, doc, legacy, one, next)

def plain(fields: Doc.Fields, +doc: Json.Json, +legacy: Bool) -> Graph.Output:
  match fields:
    case (+key, Json.Arr{+xs}) <> Nil{}:
      Lex.select(Graph.Output, Graph.union_key(key) || String.eq(key, "type"), _ =>
        flat(Lex.select(List<&2, Json.Json>, String.eq(key, "type"), _ => Doc.map2(~Json.Json, ~Json.Json, ~kind, xs), _ => xs),
          doc, legacy, String.eq(key, "oneOf"), Flat{[], [], 0n}), _ => Done{result(Json.Null{}, [])})
    case _: Done{result(Json.Null{}, [])}

def fixed(value: Json.Json) -> Json.Json:
  match value:
    case Json.Arr{Json.Str{v} <> Nil{}}: Json.Str{v}
    case _: Json.Null{}

def tags(names: List<&2, String>, +props: Json.Json, +doc: Json.Json, +legacy: Bool, +fields: Doc.Fields) -> Graph.Output:
  match names:
    case Nil{}: Done{Json.Obj{fields}}
    case +name <> rest:
      do Result<&2, &2, String, Json.Json>:
        +v : Json.Json <- shape(Maybe.default(&2, Json.Json, Json.field(props, name), Json.Obj{[]}), doc, legacy)
        +tag : Json.Json = fixed(Doc.get(v, "enum"))
        updated : Doc.Fields = Text.choose(Doc.Fields, String.eq(Doc.text(Doc.get(v, "type")), "string") && Doc.exists(tag),
          Doc.put(fields, name, tag), fields)
        tags(rest, props, doc, legacy, updated)

type Row is Data:
  Row{raw: Json.Json, tags: Json.Json}

def rows(xs: List<&2, Json.Json>, +doc: Json.Json, +legacy: Bool) -> Result<&2, &2, String, List<&2, Row>>:
  match xs:
    case Nil{}: Done{[]}
    case +raw <> rest:
      do Result<&2, &2, String, List<&2, Row>>:
        +obj : Json.Json <- shape(raw, doc, legacy)
        Lex.select(Result<&2, &2, String, List<&2, Row>>, String.eq(Doc.text(Doc.get(obj, "type")), "object") && Maybe.is_some(&2, Json.Json, Json.field(obj, "properties")), _ =>
          do Result<&2, &2, String, List<&2, Row>>:
            found : Json.Json <- tags(Doc.strings(Doc.items(Doc.get(obj, "required"))), Doc.get(obj, "properties"), doc, legacy, [])
            tail : List<&2, Row> <- rows(rest, doc, legacy)
            return Row{raw, found} <> tail, _ => Done{[]})

type Tags is Data:
  Tags{arms: List<&2, Json.Json>, refs: Doc.Fields, seen: List<&2, String>, clash: Bool}

def gather(xs: List<&2, Row>, +key: String, state: Tags) -> Maybe<&2, Tags>:
  match xs:
    case Nil{}: Some{state}
    case Row{+raw, tags} <> rest:
      Tags{arms, +refs, +seen, clash} = state
      +v = Doc.get(tags, key)
      +tag = Doc.text(v)
      +name = Text.choose(String, String.is_empty(tag), "Empty", Names.type_name(tag))
      Lex.select(Maybe<&2, Tags>, Doc.exists(v) && Bool.not(Maybe.is_some(&2, Json.Json, Json.get(refs, tag))), _ =>
        gather(rest, key, Tags{arm(tag, raw, name) <> arms, Doc.put(refs, tag, Doc.get(raw, "$ref")), name <> seen, clash || D.includes(seen, name)}), _ => None{})

def agrees(mapping: Doc.Fields, +refs: Doc.Fields) -> Bool:
  match mapping:
    case Nil{}: True{}
    case (k, v) <> rest: Equal.has_value(Json.get(refs, k), v) && agrees(rest, refs)

def numbered(xs: List<&2, Json.Json>, index: Nat) -> List<&2, Json.Json>:
  match xs:
    case Json.Arr{wire <> value <> _} <> tail:
      +i = index
      Json.Arr{[wire, value, Json.Str{"Case" ++ Nat.show(i)}]} <> numbered(tail, Nat.add(i, 1n))
    case _: []

def tagged(match_tags: Maybe<&2, Tags>, key: String, mapping: Doc.Fields) -> Graph.Output:
  match match_tags:
    case None{}: Done{Json.Null{}}
    case Some{Tags{arms, refs, _, clash}}:
      +ordered = List.reverse(&2, Json.Json, arms)
      D.result(Json.Json, agrees(mapping, refs), result(Json.Str{key}, Lex.select(List<&2, Json.Json>, clash,
        _ => numbered(ordered, 1n), _ => ordered)), "Discriminator mapping disagrees with the required literal tag")

def candidates(keys: List<&2, String>, +xs: List<&2, Row>, +disc: Json.Json) -> Graph.Output:
  match keys:
    case Nil{}: Done{Json.Null{}}
    case +key <> rest:
      +matches = List.is_empty(&2, Sigma<&2, &2, String, _ => Json.Json>, Graph.object(disc)) || Equal.equal(Doc.get(disc, "propertyName"), Json.Str{key})
      do Result<&2, &2, String, Json.Json>:
        +found : Json.Json <- Lex.select(Graph.Output, matches, _ =>
          tagged(gather(xs, key, Tags{[], [], [], False{}}), key, Graph.object(Doc.get(disc, "mapping"))), _ => Done{Json.Null{}})
        Lex.select(Graph.Output, Doc.exists(found), _ => Done{found}, _ => candidates(rest, xs, disc))

def keys(fields: Doc.Fields) -> List<&2, String>:
  match fields:
    case Nil{}: []
    case (name, _) <> tail: name <> keys(tail)

def matching(+xs: List<&2, Row>, count: Nat, disc: Json.Json) -> Graph.Output:
  match xs:
    case Row{_, tags} <> _:
      Lex.select(Graph.Output, Nat.is_eq(count, List.length(&2, Row, xs)), _ =>
        candidates(List.sort(~String, ~String.is_le, keys(Graph.object(tags))), xs, disc), _ => Done{Json.Null{}})
    case _: Done{Json.Null{}}

def find(+spec: Json.Json, doc: Json.Json, legacy: Bool) -> Graph.Output:
  +one = Maybe.is_some(&2, Json.Json, Json.field(spec, "oneOf"))
  +key = Text.choose(String, one, "oneOf", "anyOf")
  +allowed = Doc.without(Doc.without(Doc.without(Graph.object(spec), key), "type"), "discriminator")
  +xs = Doc.items(Doc.get(spec, key))
  +n = List.length(&2, Json.Json, xs)
  Lex.select(Graph.Output, Nat.is_le(2n, n) && List.is_empty(&2, Sigma<&2, &2, String, _ => Json.Json>, allowed) &&
    Equal.equal(Maybe.default(&2, Json.Json, Json.field(spec, "type"), Json.Str{"object"}), Json.Str{"object"}), _ =>
    do Result<&2, &2, String, Json.Json>:
      branches : List<&2, Row> <- rows(xs, doc, legacy)
      matching(branches, n, Doc.get(spec, "discriminator")), _ => Done{Json.Null{}})

def classify(+spec: Json.Json, +doc: Json.Json, +legacy: Bool) -> Graph.Output:
  do Result<&2, &2, String, Json.Json>:
    +r : Json.Json <- find(spec, doc, legacy)
    Lex.select(Graph.Output, Doc.exists(r), _ => Done{r}, _ => plain(Graph.object(spec), doc, legacy))

def query(args: List<&2, Json.Json>, doc: Json.Json) -> Graph.Output:
  match args:
    case spec <> Json.Boolean{legacy} <> Nil{}: classify(spec, doc, legacy)
    case _: Fail{"Expected union and version"}
