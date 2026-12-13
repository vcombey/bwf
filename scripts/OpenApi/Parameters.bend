import Base
import ./Session.bend as S
import ./Types.bend as Types
import ../Tooling/Document.bend as Doc
import ../Tooling/JsonEqual.bend as Equal
import ../Tooling/Names.bend as Names
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def token(text: String) -> Bool:
  match text:
    case SNil{}: True{}
    case SCon{+c,rest}: (Char.is_alpha(c) || Char.is_digit(c) || String.contains("!#$%&'*+.^_`|~-",Char.show(c))) && token(rest)

def header(+key: String) -> Bool:
  Bool.not(String.is_empty(key)) && token(key)

def description(+name: String, codec: Json.Json, required: Bool, repeated: Bool, blank_is_absent: Bool) -> Json.Json:
  Json.Arr{Json.Str{name} <> Json.Str{Names.identifier(name)} <> List.append(&2,Json.Json,Doc.items(codec),[Json.Boolean{required},Json.Boolean{repeated},Json.Boolean{blank_is_absent}])}

def resolved(raw: Json.Json) -> S.Job<Json.Json>:
  do S.Job<Json.Json>:
    node : Json.Json <- S.resolve("reference",raw)
    return S.at(node,1n)

def keys(xs: List<&2,Json.Json>, +fields: Doc.Fields) -> S.Job<Doc.Fields>:
  match xs:
    case Nil{}: S.Job.pure(Doc.Fields,fields)
    case input <> rest:
      do S.Job<Doc.Fields>:
        +param : Json.Json <- resolved(input)
        +location : String = S.string(param,"in")
        +name : String = S.string(param,"name")
        +key : String = location ++ " " ++ Text.choose(String,String.eq(location,"header"),String.to_lower(name),name)
        S.require(Bool.not(Doc.exists(Doc.get(Json.Obj{fields},key))),"Duplicate parameter " ++ key)
        keys(rest,Doc.put(fields,key,param))

def overlay(xs: Doc.Fields, out: Doc.Fields) -> Doc.Fields:
  match xs:
    case Nil{}: out
    case (key,value) <> rest: overlay(rest,Doc.put(out,key,value))

type Params is Data:
  Params{captures: Doc.Fields, shapes: Doc.Fields, query: List<&2,Json.Json>, headers: List<&2,Json.Json>}

def add(location: String, +name: String, value: Json.Json, shape: Json.Json, params: Params) -> Params:
  match location params:
    case "path" Params{fields,shapes,q,h}: Params{(name,value) <> fields,(name,shape) <> shapes,q,h}
    case "header" Params{p,s,q,h}: Params{p,s,q,value <> h}
    case _ Params{p,s,q,h}: Params{p,s,value <> q,h}

def default_string(+obj: Json.Json, key: String, fallback: String) -> String:
  Doc.text(Maybe.default(&2,Json.Json,Json.field(obj,key),Json.Str{fallback}))

def control_keys(fields: Doc.Fields) -> Doc.Fields:
  match fields:
    case Nil{}: []
    case (+key,value) <> rest:
      +tail = control_keys(rest)
      Text.choose(Doc.Fields,S.contains(["type","enum","minimum","maximum","minLength","maxLength","pattern"],key),(key,value) <> tail,tail)

def control_schema(+shape: Json.Json, required: Bool) -> S.Job<Json.Json>:
  +base = Doc.put(control_keys(S.fields(shape)),"present",Json.Boolean{required})
  Lex.select(S.Job<Json.Json>,String.eq(S.string(shape,"type"),"array"),_ =>
    do S.Job<Json.Json>:
      item : Json.Json <- S.resolve("schema",Doc.get(shape,"items"))
      return Json.Obj{Doc.put(base,"items",Json.Obj{control_keys(S.fields(S.at(item,1n)))})},_ => S.Job.pure(Json.Json,Json.Obj{base}))

def one(+param: Json.Json, +op: String, +location: String, +name: String, params: Params) -> S.Job<Params>:
  +path = String.eq(location,"path")
  +hdr = String.eq(location,"header")
  +style = Text.choose(String,path || hdr,"simple","form")
  +required = Doc.truth(Doc.get(param,"required"))
  +raw = Doc.get(param,"schema")
  do S.Job<Params>:
    S.require(S.contains(["path","query","header"],location),op ++ ": unsupported parameter location '" ++ location ++ "'")
    S.require(Bool.not(String.is_empty(name)) && (Bool.not(path) || Names.simple_identifier(name)),"Expected a Bend identifier, got '" ++ name ++ "'")
    S.require(Bool.not(hdr) || header(name),op ++ ": invalid or duplicate request header " ++ name)
    S.require(String.eq(default_string(param,"style",style),style) && Bool.not(Doc.truth(Doc.get(param,"allowReserved")) || Doc.exists(Doc.get(param,"content"))),
      op ++ ": unsupported serialization of " ++ name)
    S.require(Doc.exists(raw),op ++ ": parameter requires schema")
    +node : Json.Json <- S.resolve("schema",raw)
    +shape : Json.Json = S.at(node,1n)
    +repeated : Bool = String.eq(location,"query") && String.eq(S.string(shape,"type"),"array")
    S.require(Bool.not(repeated) || Doc.truth(Maybe.default(&2,Json.Json,Json.field(param,"explode"),Json.Boolean{True{}})) && Types.keys_supported(S.fields(shape),List.append(&2,String,Types.annotation_keys(),["items"])) && Doc.exists(Doc.get(shape,"items")),
      op ++ ": unsupported query array constraints or serialization of " ++ name)
    +title : String = Names.first_upper(op) ++ Text.choose(String,hdr,"Header","") ++ Names.type_name(name)
    codec : Json.Json <- Lex.select(S.Job<Json.Json>,repeated,_ => Types.scalar(Doc.get(shape,"items"),title,False{},False{}),_ => Types.scalar_node(node,title,path,False{}))
    S.require(Bool.not(path) || required,op ++ ": path parameter " ++ name ++ " must be required")
    Lex.select(S.Job<Unit>,String.eq(location,"query"),_ =>
      do S.Job<Unit>:
        controls : Json.Json <- control_schema(shape,required)
        S.save("query-controls " ++ op,name,controls),_ => S.Job.pure(Unit,Unit{}))
    return add(location,name,description(name,codec,required,repeated,False{}),shape,params)

def parameter(+p: Json.Json, op: String, +other: Params) -> S.Job<Params>:
  +name = S.string(p,"name")
  +location = S.string(p,"in")
  Lex.select(S.Job<Params>,String.eq(location,"header") && S.contains(["accept","content-type","authorization"],String.to_lower(name)),
    _ => S.Job.pure(Params,other),_ => one(p,op,location,name,other))

def ordered(p: Params) -> Params:
  Params{caps,shapes,q,h} = p
  Params{caps,shapes,List.reverse(&2,Json.Json,q),List.reverse(&2,Json.Json,h)}

def read(xs: Doc.Fields, +op: String, current: Params) -> S.Job<Params>:
  match xs:
    case Nil{}: S.Job.pure(Params,ordered(current))
    case (_,p) <> rest:
      do S.Job<Params>:
        next : Params <- parameter(p,op,current)
        read(rest,op,next)

# writeOnly is a projection rule for forms. It has no effect on the scalar proof.
def valid_write(shape: Json.Json) -> Bool:
  +flag = Maybe.default(&2,Json.Json,Json.field(shape,"writeOnly"),Json.Boolean{False{}})
  Equal.equal(flag,Json.Boolean{Doc.truth(flag)})

def sensitive(+shape: Json.Json) -> Bool:
  Doc.truth(Doc.get(shape,"writeOnly")) || String.eq(S.string(shape,"format"),"password")

def form_fields(xs: Doc.Fields, +required: List<&2,Json.Json>, +name: String, +op: String) -> S.Job<List<&2,Json.Json>>:
  match xs:
    case Nil{}: S.Job.pure(List<&2,Json.Json>,[])
    case (+key,raw) <> rest:
      do S.Job<List<&2,Json.Json>>:
        +node : Json.Json <- S.resolve("schema",raw)
        +shape : Json.Json = S.at(node,1n)
        +many : Bool = String.eq(S.string(shape,"type"),"array")
        S.require(Bool.not(many) || Types.keys_supported(S.fields(shape),List.append(&2,String,Types.annotation_keys(),["items","writeOnly"])),op ++ ": unsupported form array constraints")
        +item : Json.Json <- Lex.select(S.Job<Json.Json>,many,_ => S.resolve("schema",Doc.get(shape,"items")),_ => S.Job.pure(Json.Json,node))
        +scalar : Json.Json = S.at(item,1n)
        S.require(valid_write(shape) && valid_write(scalar),op ++ ": writeOnly must be a boolean")
        clean : Json.Json = Json.Obj{Doc.without(S.fields(scalar),"writeOnly")}
        codec : Json.Json <- Types.scalar_node(Json.Arr{[S.at(item,0n),clean]},name ++ Names.type_name(key),False{},False{})
        +present : Bool = Doc.contains(required,key)
        +blank_is_absent : Bool = Bool.not(present || many) && String.eq(S.string(shape,"format"),"password")
        +control : Json.Json <- control_schema(shape,present)
        +rule : Json.Json = Text.choose(Json.Json,sensitive(shape) || sensitive(scalar),Json.Obj{Doc.put(S.fields(control),"secret",Json.Boolean{True{}})},control)
        S.save("form-controls " ++ op,key,Text.choose(Json.Json,blank_is_absent,
          Json.Obj{Doc.put(S.fields(rule),"blankIsAbsent",Json.Boolean{True{}})},rule))
        tail : List<&2,Json.Json> <- form_fields(rest,required,name,op)
        return description(key,codec,present,many,blank_is_absent) <> tail

type Form is Data:
  Form{params: Json.Json, allowed: Json.Json, component: String}

def str(s: String) -> Json.Json:
  Json.Str{s}

def fields_list(xs: Doc.Fields) -> Json.Json:
  Json.Arr{Doc.map2(~String,~Json.Json,~str,List.sort(~String,~String.is_le,S.keys(xs)))}

def form(+body: Json.Json, +op: String, +live: Bool) -> S.Job<Form>:
  +content = Doc.get(body,"content")
  +url = Doc.get(content,"application/x-www-form-urlencoded")
  +json = Doc.get(content,"application/json")
  +media = Text.choose(Json.Json,live && Bool.not(Doc.exists(url)),json,url)
  Lex.select(S.Job<Form>,Doc.exists(media),_ =>
    do S.Job<Form>:
      S.require(Bool.not(live && Doc.exists(url) && Doc.exists(json)) || Equal.equal(Doc.get(url,"schema"),Doc.get(json,"schema")),
        op ++ ": JSON and URL-encoded validation must use the same schema")
      +node : Json.Json <- S.resolve("schema",Doc.get(media,"schema"))
      +obj : Json.Json = S.at(node,1n)
      +props : Doc.Fields = S.fields(Doc.get(obj,"properties"))
      +req : List<&2,Json.Json> = Doc.items(Doc.get(obj,"required"))
      +extra : Json.Json = Maybe.default(&2,Json.Json,Json.field(obj,"additionalProperties"),Json.Boolean{True{}})
      S.require(String.eq(S.string(obj,"type"),"object") && Types.keys_supported(S.fields(obj),List.append(&2,String,Types.annotation_keys(),["properties","required","additionalProperties","externalDocs","$comment"])) &&
        List.is_empty(&2,Sigma<&2,&2,String,_ => Json.Json>,S.fields(Doc.get(media,"encoding"))),op ++ ": unsupported form schema or encoding")
      S.require(Types.required(req,S.keys(props)) && (Equal.equal(extra,Json.Boolean{True{}}) || Equal.equal(extra,Json.Boolean{False{}})),op ++ ": unsupported additional or required form properties")
      +closed : Bool = Equal.equal(extra,Json.Boolean{False{}})
      +fields : Json.Json = Text.choose(Json.Json,closed,fields_list(props),Json.Null{})
      +params : List<&2,Json.Json> <- form_fields(props,req,Types.named(node,Names.first_upper(op) ++ "Body"),op)
      component : Json.Json <- S.resolve("reference",Doc.get(media,"schema"))
      +label : String = Types.named(component,"")
      Lex.select(S.Job<Unit>,String.is_empty(label),_ => S.Job.pure(Unit,Unit{}),_ =>
        S.save("bodies",label,Json.Arr{[Json.Str{label},Json.Arr{params},Json.Boolean{closed}]}))
      return Form{Json.Arr{params},fields,label},_ => S.Job.pure(Form,Form{Json.Null{},Json.Null{},""}))
