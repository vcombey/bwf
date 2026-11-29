import Base
import ./Codecs.bend as Codecs
import ../../scripts/Tooling/Document.bend as Doc
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as J

def object_fields(v: J.Json) -> Doc.Fields:
  match v:
    case J.Obj{rows}: rows
    case _: []

def model(+name: String, schema: J.Json) -> J.Json:
  Codecs.contract(Codecs.models([name],0,[(name,schema)],[]),"3.1.0")

def line(i: Nat, raw: String, answer: J.Json) -> String:
  Codecs.render(J.Arr{[J.Number{Nat.show(i)},J.Str{raw},answer]})

def payload(i: Nat, v: J.Json, valid: Bool) -> String:
  +envelope : J.Json = J.Obj{[("payload",v)]}
  line(i,Codecs.render(envelope),Text.choose(J.Json,valid,envelope,J.Null{}))

def basic(+i: Nat, v: J.Json) -> List<&2,String>:
  [payload(i,v,True{}),line(i,"{}",J.Null{}),line(i,"[]",J.Null{}),line(i,"{\"payload\":0,\"payload\":0}",J.Null{})]

def values(xs: List<&2,J.Json>, +i: Nat, +valid: Bool) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case v <> rest: payload(i,v,valid) <> values(rest,i,valid)

def header(names: List<&2,String>, schemas: Doc.Fields, version: String) -> String:
  Codecs.render(J.Obj{[("models",J.Arr{Doc.map2(~String,~J.Json,~(s => J.Str{s}),names)}),("schemas",J.Obj{schemas}),("version",J.Str{version})]})
