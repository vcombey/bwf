import Base
import ../Tooling/Document.bend as Doc
import ../../libs/json/Json.bend as Json

def operation(xs: Doc.Fields, +alias: String, +routes: Doc.Fields) -> Doc.Fields:
  match xs:
    case Nil{}: routes
    case (+key,Json.Obj{form}) <> rest:
      members = Doc.items(Doc.get(Json.Obj{routes},key))
      value : Json.Json = Json.Obj{Doc.put(form,"alias",Json.Str{alias})}
      operation(rest,alias,Doc.put(routes,key,Json.Arr{List.append(&2,Json.Json,members,[value])}))
    case _ <> rest: operation(rest,alias,routes)

def fields(value: Json.Json) -> Doc.Fields:
  match value:
    case Json.Obj{xs}: xs
    case _: []

def imported(contract: Json.Json, alias: String, routes: Json.Json) -> Json.Json:
  match contract:
    case Json.Obj{forms}: Json.Obj{operation(forms,alias,fields(routes))}
    case _: routes

def routes(xs: Doc.Fields, +forms: Json.Json, out: Json.Json) -> Json.Json:
  match xs:
    case Nil{}: out
    case (alias,Json.Str{path}) <> rest: routes(rest,forms,imported(Doc.get(forms,path),alias,out))
    case _ <> rest: routes(rest,forms,out)

def views(xs: Doc.Fields, +forms: Json.Json) -> Doc.Fields:
  match xs:
    case (path,Json.Arr{Json.Obj{meta} <> Json.Obj{+imports} <> source <> Nil{}}) <> tail:
      context : Json.Json = Json.Obj{("source",source) <> ("imports",Json.Obj{imports}) <> ("routes",routes(imports,forms,Json.Null{})) <> meta}
      (path,context) <> views(tail,forms)
    case _: []
