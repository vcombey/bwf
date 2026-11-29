import Base
import ./Domain.bend as D
import ./Normalize.bend as Normalize
import ./Reference.bend as Ref
import ../Tooling/Document.bend as Doc
import ../Tooling/JsonEqual.bend as Equal
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json
import ../../libs/openapi/Url.bend as Url

def Output() -> Type:
  Result<&2, &2, String, Json.Json>

type Node is Data:
  Node{name: Json.Json, value: Json.Json, description: Json.Json}

def ResultNode() -> Type:
  Result<&2, &2, String, Node>

def array_at(key: Result<&2, &2, String, U32>, xs: List<&2, Json.Json>) -> Maybe<&2, Json.Json>:
  match key:
    case Done{n}: List.get(&2, Json.Json, xs, U32.to_nat(n))
    case Fail{_}: None{}

def index(+xs: List<&2, Json.Json>, +key: String) -> Maybe<&2, Json.Json>:
  match xs:
    case Nil{}: None{}
    case _:
      # Reject out-of-range indices before converting to unary Nat.
      Lex.select(Maybe<&2, Json.Json>, Url.magnitude(key) && Url.integer_le(key, Nat.show(List.length(&2, Json.Json, xs))),
        _ => array_at(Url.parse_u32(key), xs), _ => None{})

def member(value: Json.Json, key: String) -> Maybe<&2, Json.Json>:
  match value:
    case Json.Arr{xs}: index(xs, key)
    case Json.Obj{xs}: Json.get(xs, key)
    case _: None{}

def pointer(path: List<&2, String>, value: Maybe<&2, Json.Json>, +ref: String) -> Output:
  match path value:
    case _ None{}: Fail{"Unresolved JSON pointer " ++ ref}
    case Nil{} Some{v}: Done{v}
    case key <> tail Some{v}: pointer(tail, member(v, key), ref)

@unsafe
def follow(step: Json.Json, +doc: Json.Json, +legacy: Bool, +seen: List<&2, String>, +name: Json.Json, +description: Json.Json) -> ResultNode:
  match step:
    case Json.Arr{Json.Null{} <> +v <> Nil{}}:
      Done{Node{name, v, Text.choose(Json.Json, Doc.exists(description), description, Doc.get(v, "description"))}}
    case Json.Arr{Json.Str{+ref} <> Json.Arr{xs} <> Nil{}}:
      +keys = Doc.strings(xs)
      do Result<&2, &2, String, Node>:
        _ : Unit <- D.result(Unit, Bool.not(D.includes(seen, ref)), Unit{}, "Unsupported or circular reference " ++ ref)
        target : Json.Json <- pointer(keys, Some{doc}, ref)
        resolve(target, doc, legacy, ref <> seen, Text.choose(Json.Json, Doc.exists(name), name,
          Json.Str{Maybe.default(&2, String, List.last(&2, String, keys), "")}))
    case _: Fail{"Invalid reference descriptor"}

def resolve(+raw: Json.Json, doc: Json.Json, +legacy: Bool, seen: List<&2, String>, name: Json.Json) -> ResultNode:
  do Result<&2, &2, String, Node>:
    step : Json.Json <- Ref.resolve(raw, legacy)
    follow(step, doc, legacy, seen, name, Doc.get(raw, "description"))

def object(value: Json.Json) -> Doc.Fields:
  match value:
    case Json.Obj{fields}: fields
    case _: []

def record_keys(fields: Doc.Fields) -> Bool:
  match fields:
    case Nil{}: True{}
    case (k, _) <> tail: D.includes(["type", "properties", "required", "additionalProperties"], k) && record_keys(tail)

def put_props(xs: Doc.Fields, +props: Doc.Fields) -> Maybe<&2, Doc.Fields>:
  match xs:
    case Nil{}: Some{props}
    case (+key, +v) <> tail:
      +prior = Json.get(props, key)
      Lex.select(Maybe<&2, Doc.Fields>, Maybe.is_some(&2, Json.Json, prior) && Bool.not(Equal.has_value(prior, v)),
        _ => None{}, _ => put_props(tail, Doc.put(props, key, v)))

def unique(xs: List<&2, String>, +seen: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}: seen
    case +h <> rest: unique(rest, Text.choose(List<&2, String>, D.includes(seen, h), seen, h <> seen))

def strings(xs: List<&2, String>) -> List<&2, Json.Json>:
  match xs:
    case Nil{}: []
    case h <> rest: Json.Str{h} <> strings(rest)

def open_records(parts: List<&2, Json.Json>, props: Maybe<&2, Doc.Fields>, +required: List<&2, String>, +declared: Bool) -> Maybe<&2, Json.Json>:
  match parts props:
    case _ None{}: None{}
    case Nil{} Some{values}: Text.choose(Maybe<&2, Json.Json>, declared,
      Some{Json.Obj{[("type", Json.Str{"object"}), ("properties", Json.Obj{values}), ("required", Json.Arr{strings(List.sort(~String, ~String.is_le, required))})]}}, None{})
    case Json.Obj{+fields} <> rest Some{values}:
      +kind = Json.get(fields, "type")
      +additional = Json.get(fields, "additionalProperties")
      +obj = Equal.has_value(kind, Json.Str{"object"})
      Lex.select(Maybe<&2, Json.Json>, record_keys(fields) && (obj || Bool.not(Maybe.is_some(&2, Json.Json, kind))) &&
        (Equal.has_value(additional, Json.Boolean{True{}}) || Bool.not(Maybe.is_some(&2, Json.Json, additional))),
        _ => open_records(rest, put_props(object(Doc.get(Json.Obj{fields}, "properties")), values),
          unique(Doc.strings(Doc.items(Doc.get(Json.Obj{fields}, "required"))), required), obj || declared), _ => None{})
    case _ _: None{}

def kinds(value: Json.Json) -> List<&2, Json.Json>:
  match value:
    case Json.Arr{xs}: xs
    case _: [value]

def included(xs: List<&2, Json.Json>, +allowed: List<&2, Json.Json>) -> Bool:
  match xs:
    case Nil{}: True{}
    case Json.Str{+k} <> rest: (Doc.contains(allowed, k) || (String.eq(k, "integer") && Doc.contains(allowed, "number"))) && included(rest, allowed)
    case _: False{}

def satisfies(item: Node, +allowed: List<&2, Json.Json>, legacy: Bool) -> Bool:
  match item:
    case Node{_, Json.Obj{+fields}, _}:
      included(kinds(Doc.get(Json.Obj{fields}, "type")), allowed) &&
        (Bool.not(legacy && Doc.truth(Doc.get(Json.Obj{fields}, "nullable"))) || Doc.contains(allowed, "null"))
    case _: False{}

def redundant(xs: List<&2, Json.Json>, +doc: Json.Json, +legacy: Bool, +allowed: List<&2, Json.Json>) -> Result<&2, &2, String, Bool>:
  match xs:
    case Nil{}: Done{True{}}
    case h <> tail:
      do Result<&2, &2, String, Bool>:
        node : Node <- resolve(h, doc, legacy, [], Json.Null{})
        Lex.select(Result<&2, &2, String, Bool>, satisfies(node, allowed, legacy), _ => redundant(tail, doc, legacy, allowed), _ => Done{False{}})

def union_key(+key: String) -> Bool:
  String.eq(key, "oneOf") || String.eq(key, "anyOf")

def simplify_union(+key: String, branches: Json.Json, allowed: Json.Json, +orig: Json.Json, doc: Json.Json, legacy: Bool) -> Output:
  match branches:
    case Json.Arr{+xs}:
      Lex.select(Output, union_key(key), _ =>
        do Result<&2, &2, String, Json.Json>:
          ok : Bool <- redundant(xs, doc, legacy, kinds(allowed))
          return Text.choose(Json.Json, ok, Json.Obj{[(key, branches)]}, orig), _ => Done{orig})
    case _: Done{orig}

def simplify(shape: Json.Json, +doc: Json.Json, +legacy: Bool) -> Output:
  match shape:
    case Json.Obj{(+a, +x) <> (+b, +y) <> Nil{}}:
      Lex.select(Output, String.eq(a, "type"), _ => simplify_union(b, y, x, shape, doc, legacy),
        _ => Lex.select(Output, String.eq(b, "type"), _ => simplify_union(a, x, y, shape, doc, legacy), _ => Done{shape}))
    case _: Done{shape}

def value(node: Node) -> Json.Json:
  Node{_, v, _} = node
  v

@unsafe
def parts(xs: List<&2, Json.Json>, +doc: Json.Json, +legacy: Bool, +parents: List<&2, String>) -> Result<&2, &2, String, List<&2, Json.Json>>:
  match xs:
    case Nil{}: Done{[]}
    case h <> rest:
      do Result<&2, &2, String, List<&2, Json.Json>>:
        n : Node <- schema(h, doc, legacy, parents)
        tail : List<&2, Json.Json> <- parts(rest, doc, legacy, parents)
        return value(n) <> tail

def merged(branches: Json.Json, +shape: Json.Json, +doc: Json.Json, +legacy: Bool, ref: Json.Json, +parents: List<&2, String>) -> Output:
  match branches:
    case Json.Arr{+h <> +tail}:
      +key = Doc.text(ref)
      do Result<&2, &2, String, Json.Json>:
        _ : Unit <- D.result(Unit, String.is_empty(key) || Bool.not(D.includes(parents, key)), Unit{}, "Recursive allOf schema")
        xs : List<&2, Json.Json> <- parts(h <> tail, doc, legacy, key <> parents)
        suffix : Json.Json = Json.Obj{Doc.without(object(shape), "allOf")}
        simplify(Maybe.default(&2, Json.Json, open_records(List.append(&2, Json.Json, xs, [suffix]), Some{[]}, [], False{}), shape), doc, legacy)
    case _: simplify(shape, doc, legacy)

def normalized(resolved: Node, doc: Json.Json, +legacy: Bool, ref: Json.Json, parents: List<&2, String>) -> ResultNode:
  Node{name, raw, description} = resolved
  do Result<&2, &2, String, Node>:
    +shape : Json.Json <- Normalize.basic(raw, legacy)
    v : Json.Json <- merged(Doc.get(shape, "allOf"), shape, doc, legacy, ref, parents)
    return Node{name, v, description}

def schema(+raw: Json.Json, +doc: Json.Json, +legacy: Bool, parents: List<&2, String>) -> ResultNode:
  do Result<&2, &2, String, Node>:
    node : Node <- resolve(raw, doc, legacy, [], Json.Null{})
    normalized(node, doc, legacy, Doc.get(raw, "$ref"), parents)

def describe(item: Node, normalized: Bool) -> Json.Json:
  Node{name, v, description} = item
  match normalized:
    case True{}: Json.Arr{[name, v, description]}
    case False{}: Json.Arr{[name, v]}

def query(args: List<&2, Json.Json>, +doc: Json.Json, +normalized: Bool) -> Output:
  match args:
    case +raw <> Json.Boolean{+legacy} <> Nil{}:
      do Result<&2, &2, String, Json.Json>:
        node : Node <- Lex.select(ResultNode, normalized, _ => schema(raw, doc, legacy, []), _ => resolve(raw, doc, legacy, [], Json.Null{}))
        return describe(node, normalized)
    case _: Fail{"Expected schema and version"}
