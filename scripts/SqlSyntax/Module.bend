import Base
import ./Parser.bend as P
import ../../libs/json/Json.bend as Json

def mask(text: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{'\n',rest}: SCon{'\n',mask(rest)}
    case SCon{_,rest}: SCon{' ',mask(rest)}

type Scan is Data:
  Scan{syntax: String, records: List<&2, Json.Json>}

def masked(blocks: List<&2,P.Query>, +source: String, +offset: Nat, parts: List<&2,String>, records: List<&2,Json.Json>) -> Scan:
  match blocks:
    case Nil{}: Scan{String.join(List.reverse(&2,String,String.drop(source,offset) <> parts),""),List.reverse(&2,Json.Json,records)}
    case P.Query{+start,+end,_,_,_,name} <> rest:
      prefix = String.take(String.drop(source,offset),Nat.sub(start,offset))
      body = mask(String.take(String.drop(source,start),Nat.sub(end,start)))
      masked(rest,source,end,body <> prefix <> parts,P.optional(name) <> records)

def descriptor(result: Scan) -> Json.Json:
  match result:
    case Scan{syntax,records}: Json.Arr{[Json.Str{syntax},Json.Arr{records}]}

def scanned(queries: P.Queries, source: String, module: Bool) -> Json.Json:
  match queries module:
    case P.Queries{blocks} True{}: descriptor(masked(blocks,source,0n,[],[]))
    case result _: P.json_scan(result)
