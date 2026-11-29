import Base
import ./Generator.bend as G
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/JsonEqual.bend as Eq
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/openapi/Url.bend as Url
import ../../libs/json/Json.bend as J

def matches(xs: List<&2,J.Json>, +v: J.Json) -> Bool:
  match xs:
    case Nil{}: False{}
    case x <> rest: Eq.equal(x,v) || matches(rest,v)

def keys(xs: Doc.Fields) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case (key,_) <> rest: key <> keys(rest)

def required(xs: List<&2,String>, +fields: Doc.Fields) -> Bool:
  match xs:
    case Nil{}: True{}
    case key <> rest: List.contains(~String,~String.eq,keys(fields),key) && required(rest,fields)

@unsafe
def accepts(+s: J.Json, +v: J.Json) -> Bool:
  +en = Doc.get(s,"enum")
  +union = Doc.get(s,"oneOf")
  (Bool.not(Doc.exists(en)) || matches(Doc.items(en),v)) &&
    Lex.select(Bool,Doc.exists(union),_ => U32.is_eq(branches(Doc.items(union),v),1),
      _ => kinds(Doc.get(s,"type"),s,v))

def branches(xs: List<&2,J.Json>, +v: J.Json) -> U32:
  match xs:
    case Nil{}: 0
    case x <> rest: U32.add(Bool.to_u32(accepts(x,v)),branches(rest,v))

def check_field(found: Maybe<&2,J.Json>, extra: J.Json, +v: J.Json) -> Bool:
  match found extra:
    case Some{s} _: accepts(s,v)
    case None{} J.Boolean{b}: b
    case None{} J.Null{}: True{}
    case None{} s: accepts(s,v)

def fields(xs: Doc.Fields, +props: J.Json, +extra: J.Json) -> Bool:
  match xs:
    case Nil{}: True{}
    case (key,+v) <> rest: check_field(J.field(props,key),extra,v) && fields(rest,props,extra)

def items(xs: List<&2,J.Json>, +item: J.Json) -> Bool:
  match xs:
    case Nil{}: True{}
    case x <> rest: accepts(item,x) && items(rest,item)

@unsafe
def some_kind(xs: List<&2,J.Json>, +s: J.Json, +v: J.Json) -> Bool:
  match xs:
    case Nil{}: False{}
    case x <> rest: kinds(x,s,v) || some_kind(rest,s,v)

@unsafe
def kinds(t: J.Json, +s: J.Json, v: J.Json) -> Bool:
  match t v:
    case J.Arr{xs} x: some_kind(xs,s,x)
    case J.Str{"null"} J.Null{}: True{}
    case J.Str{"boolean"} J.Boolean{_}: True{}
    case J.Str{"number"} J.Number{_}: True{}
    case J.Str{"string"} J.Str{_}: True{}
    case J.Str{"integer"} J.Number{+n}: Url.integer(n) && (Bool.not(String.eq(Doc.text(Doc.get(s,"format")),"int64")) ||
      Url.integer_le("-9223372036854775808",n) && Url.integer_le(n,"9223372036854775807"))
    case J.Str{"array"} J.Arr{xs}: items(xs,Doc.get(s,"items"))
    case J.Str{"object"} J.Obj{+xs}: required(Doc.strings(Doc.items(Doc.get(s,"required"))),xs) && fields(xs,Doc.get(s,"properties"),Doc.get(s,"additionalProperties"))
    case _ _: False{}

def probes(+seed: U32) -> List<&2,J.Json>:
  +str = G.string(seed)
  [J.Null{},J.Boolean{True{}},J.Boolean{False{}},str,G.integer(seed),J.Number{U32.show(U32.mod(seed,100)) ++ ".125"},
    J.Obj{[]},J.Arr{[]},J.Obj{[("on",J.Null{})]},J.Obj{[("on",J.Boolean{True{}})]},J.Arr{[G.string(G.next(seed))]},
    J.Obj{[("line-1",str)]},J.Number{"1180591620" ++ U32.show(G.next(seed)) ++ "999"}]
