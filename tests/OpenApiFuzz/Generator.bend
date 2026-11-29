import Base
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as J

# Each recursive branch receives its own deterministic pseudorandom stream.
def next(seed: U32) -> U32:
  U32.add(U32.mul(seed,1664525),1013904223)

def pick(-A: Data, +xs: List<&2,A>, seed: U32, fallback: A) -> A:
  Maybe.default(&2,A,List.get(&2,A,xs,U32.to_nat(U32.mod(U32.div(seed,256),U32.from_nat(List.length(&2,A,xs))))),fallback)

def names() -> List<&2,String>:
  ["name","line-1","type","bwf_name","é","x/y","a~b"]

def field(seed: U32) -> String:
  pick(String,names(),seed,"name")

def string(seed: U32) -> J.Json:
  J.Str{pick(String,["","a/b~","on","é🙂","\"\\\n","null"],seed,"")}

def integer(seed: U32) -> J.Json:
  J.Number{pick(String,["-9223372036854775808","-123","0","9007199254740993","9223372036854775807"],seed,"0")}

def kind(name: String, fields: Doc.Fields) -> J.Json:
  J.Obj{("type",J.Str{name}) <> fields}

type Sample is Data:
  Sample{schema: J.Json, value: J.Json}

def primitive(tag: U32, +seed: U32) -> Sample:
  match tag:
    case 0: Sample{kind("null",[]),J.Null{}}
    case 1: Sample{kind("string",[]),string(seed)}
    case 2:
      +xs : List<&2,String> = ["on","off","in-progress","+1"]
      Sample{kind("string",[("enum",J.Arr{Doc.map2(~String,~J.Json,~(x => J.Str{x}),xs)})]),J.Str{pick(String,xs,seed,"on")}}
    case 3: Sample{kind("integer",[("format",J.Str{"int64"})]),integer(seed)}
    case 4: Sample{kind("boolean",[]),J.Boolean{U32.is_eq(U32.mod(seed,2),0)}}
    case _: Sample{kind("number",[]),J.Number{pick(String,["-12.75","1e-30","9.5e125"],seed,"0")}}

def nullable(sample: Sample, seed: U32) -> Sample:
  match sample:
    case Sample{J.Obj{+fields},+v}:
      +t = Doc.get(J.Obj{fields},"type")
      Lex.select(Sample,Doc.exists(Doc.get(J.Obj{fields},"enum")) || String.is_empty(Doc.text(t)) || String.eq(Doc.text(t),"null"),
        _ => Sample{J.Obj{fields},v},_ => Sample{J.Obj{Doc.put(fields,"type",J.Arr{[t,J.Str{"null"}]})},
          Text.choose(J.Json,U32.is_eq(U32.mod(seed,2),0),v,J.Null{})})
    case other: other

def record(a: Sample,b: Sample,c: Sample,+seed: U32) -> Sample:
  Sample{sa,va} = a
  Sample{sb,vb} = b
  Sample{sc,vc} = c
  +i = U32.mod(U32.div(seed,256),7)
  +ka = field(U32.mul(i,256))
  +kb = field(U32.mul(U32.add(i,2),256))
  +kc = field(U32.mul(U32.add(i,4),256))
  vs : Doc.Fields = (ka,va) <> List.append(&2,Sigma<&2,&2,String,_ => J.Json>,Text.choose(Doc.Fields,U32.is_eq(U32.mod(seed,2),0),[(kb,vb)],[]),
    Text.choose(Doc.Fields,U32.is_lt(U32.mod(seed,4),2),[(kc,vc)],[]))
  Sample{kind("object",[("properties",J.Obj{[(ka,sa),(kb,sb),(kc,sc)]}),("additionalProperties",J.Boolean{False{}}),("required",J.Arr{[J.Str{ka}]})]),J.Obj{vs}}

def composite(tag: U32, sample: Sample, +seed: U32) -> Sample:
  match tag sample:
    case 6 Sample{s,+v}: Sample{kind("array",[("items",s)]),J.Arr{Text.choose(List<&2,J.Json>,U32.is_eq(U32.mod(seed,3),0),[v,v,v],Text.choose(List<&2,J.Json>,U32.is_eq(U32.mod(seed,3),1),[v,v],[v]))}}
    case 7 Sample{s,v}: Sample{kind("object",[("additionalProperties",s)]),J.Obj{[(field(seed),v)]}}
    case _ x: nullable(x,seed)

def specimen(depth: Nat, +seed: U32) -> Sample:
  match depth:
    case 0n: primitive(U32.mod(U32.div(seed,256),6),next(seed))
    case 1n+left:
      +remaining = left
      +tag = U32.mod(U32.div(seed,256),10)
      +s = next(seed)
      Lex.select(Sample,U32.is_lt(tag,6),_ => primitive(tag,s),_ =>
        Lex.select(Sample,U32.is_eq(tag,8),_ => record(specimen(remaining,s),specimen(remaining,next(s)),specimen(remaining,next(next(s))),seed),
          _ => composite(tag,specimen(remaining,s),seed)))
