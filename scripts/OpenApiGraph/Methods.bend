import Base
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def method(s: String) -> Bool:
  List.contains(~String,~String.eq,["get","post","put","patch","delete","head","options","trace"],s)

def additional_methods(xs: Doc.Fields, +oas32: Bool) -> Result<&2,&2,String,Doc.Fields>:
  match xs:
    case Nil{}: Done{[]}
    case (+verb,spec) <> rest:
      do Result<&2,&2,String,Doc.Fields>:
        _ : Unit <- Lex.select(Result<&2,&2,String,Unit>,Http.header_name(verb),_ => Done{Unit{}},_ => Fail{"Invalid HTTP method " ++ verb})
        fixed : Bool = (String.eq(verb,String.to_upper(verb)) && method(String.to_lower(verb))) || (oas32 && String.eq(verb,"QUERY"))
        _ : Unit <- Lex.select(Result<&2,&2,String,Unit>,fixed,_ => Fail{"Use the fixed OpenAPI field for " ++ verb},_ => Done{Unit{}})
        tail : Doc.Fields <- additional_methods(rest,oas32)
        return (verb,spec) <> tail

def additional_map(value: Json.Json, oas32: Bool) -> Result<&2,&2,String,Doc.Fields>:
  match value:
    case Json.Obj{fields}: additional_methods(fields,oas32)
    case _: Fail{"Expected an object mapping HTTP method names to operations"}

def classify(direct: Bool, additional: Bool, extension: Bool, +key: String, +value: Json.Json, +oas32: Bool) -> Result<&2,&2,String,Doc.Fields>:
  match direct additional extension:
    case True{} _ _: Text.choose(Result<&2,&2,String,Doc.Fields>,oas32,Done{[("QUERY",value)]},
      Fail{"query requires OpenAPI 3.2; use x-oai-additionalOperations.QUERY in 3.0 or 3.1"})
    case _ True{} _: Lex.select(Result<&2,&2,String,Doc.Fields>,oas32,_ => additional_map(value,oas32),
      _ => Fail{"additionalOperations requires OpenAPI 3.2"})
    case _ _ True{}: Lex.select(Result<&2,&2,String,Doc.Fields>,oas32,
      _ => Fail{"Use additionalOperations or the query field in OpenAPI 3.2"},_ => additional_map(value,oas32))
    case _ _ _: Done{Text.choose(Doc.Fields,method(key),[(String.to_upper(key),value)],[])}

def operation_fields(+key: String, +value: Json.Json, +oas32: Bool) -> Result<&2,&2,String,Doc.Fields>:
  classify(String.eq(key,"query"),String.eq(key,"additionalOperations"),String.eq(key,"x-oai-additionalOperations"),key,value,oas32)

def operations(xs: Doc.Fields, +oas32: Bool) -> Result<&2,&2,String,Doc.Fields>:
  match xs:
    case Nil{}: Done{[]}
    case (key,spec) <> rest:
      do Result<&2,&2,String,Doc.Fields>:
        items : Doc.Fields <- operation_fields(key,spec,oas32)
        tail : Doc.Fields <- operations(rest,oas32)
        return List.append(&2,Sigma<&2,&2,String,_ => Json.Json>,items,tail)

def read(args: List<&2,Json.Json>) -> Result<&2,&2,String,Json.Json>:
  match args:
    case Json.Obj{fields} <> Json.Boolean{oas32} <> Nil{}:
      do Result<&2,&2,String,Json.Json>:
        verbs : Doc.Fields <- operations(fields,oas32)
        return Json.Obj{verbs}
    case _: Fail{"Expected a path item object"}
