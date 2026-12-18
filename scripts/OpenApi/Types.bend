import Base
import ./Session.bend as S
import ../Tooling/Document.bend as Doc
import ../Tooling/JsonEqual.bend as Equal
import ../Tooling/Names.bend as Names
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def named(+node: Json.Json, fallback: String) -> String:
  +ref = Doc.text(S.at(node,0n))
  Text.choose(String,String.is_empty(ref),fallback,Names.type_name(ref))

def register(+table: String, +name: String, +item: Json.Json, message: String) -> S.Job<Unit>:
  do S.Job<Unit>:
    +old : Json.Json <- S.lookup(table,name)
    S.require(Bool.not(Doc.exists(old)) || Equal.equal(old,item),message ++ name)
    S.save(table,name,item)

def enum(value: Json.Json) -> Bool:
  match value:
    case Json.Arr{_}: True{}
    case _: False{}

def uuid_validator() -> Json.Json:
  Json.Str{"def db_uuid(text: String, +index: U32) -> Bool:\n  match text:\n" ++
    "    case SNil{}: U32.is_eq(index, 36)\n    case SCon{+c, tail}:\n" ++
    "      dash = List.contains(~U32, ~U32.is_eq, [8, 13, 18, 23], index)\n" ++
    "      Text.choose(Bool, dash, Char.is_eq(c, '-'), U32.is_lt(Text.hex_value(c), 16)) && db_uuid(tail, U32.add(index, 1))"}

def sql_definition(+name: String, +definition: Json.Json, +uuid: Json.Json, shared: Bool, boolean: Bool, checks: Json.Json) -> Json.Json:
  +result = "Result<&2, &2, String, " ++ name ++ ">"
  +table = String.quote(Doc.text(uuid))
  +body = Lex.select(String,Doc.exists(uuid),_ =>
    "def " ++ name ++ "() -> Data:\n  Sql.Id<" ++ table ++ ">\n\n" ++
    "def encode_" ++ name ++ "(v: " ++ name ++ ") -> String:\n  Sql.Id{value, _} = v\n  value\n\n" ++
    "def decode_" ++ name ++ "(+value: String) -> " ++ result ++ ":\n  Text.choose(" ++ result ++ ", " ++
    String.join("db_uuid(value, 0)" <> Doc.strings(Doc.items(checks)), " && ") ++
    ", Sql.id_cell(" ++ table ++ ",Some{value}),Fail{\"Invalid UUID\"})",
    _ => Doc.text(definition))
  Lex.select(Json.Json,shared,_ => Json.Str{body ++ "\n\ndef db_cell_" ++ name ++ "(cell: Maybe<&2,String>) -> " ++ result ++ ":\n" ++
    "  do " ++ result ++ ":\n    value : " ++ Text.choose(String,boolean,
      "Bool <- Sql.boolean_cell(cell)\n    make_", "String <- Sql.text_cell(cell)\n    decode_") ++ name ++ "(value)"},_ => definition)

def scalar_result(row: Json.Json, +shape: Json.Json) -> S.Job<Json.Json>:
  match row:
    case Json.Arr{+codec <> +checks <> +definition <> Nil{}}:
      +name = Doc.text(S.at(codec,0n))
      do S.Job<Json.Json>:
        Lex.select(S.Job<Unit>,Doc.exists(checks),_ =>
          do S.Job<Unit>:
            register("types",name,Json.Arr{[shape,checks]},"Conflicting Bend type ")
            +shared : Json.Json <- S.lookup("sharedNames",name)
            +uuid : Json.Json <- S.lookup("uuidKeys",name)
            Lex.select(S.Job<Unit>,Doc.exists(uuid),_ => S.save("definitions","db_uuid",uuid_validator()),_ => S.Job.pure(Unit,Unit{}))
            Lex.select(S.Job<Unit>,enum(definition),_ => S.save("enums",name,definition),_ => S.Job.pure(Unit,Unit{}))
            Lex.select(S.Job<Unit>,Bool.not(enum(definition)) || Doc.truth(shared),_ =>
              S.save("definitions",name,sql_definition(name,definition,uuid,Doc.truth(shared),String.eq(Doc.text(Doc.get(shape,"type")),"boolean"),checks)),
              _ => S.Job.pure(Unit,Unit{})),_ => S.Job.pure(Unit,Unit{}))
        return codec
    case _: S.fail(Json.Json,"Invalid scalar compiler reply")

def scalar_node(+node: Json.Json, suggested: String, segment: Bool, header: Bool) -> S.Job<Json.Json>:
  +shape = S.at(node,1n)
  do S.Job<Json.Json>:
    +component : String = Doc.text(S.at(node,0n))
    +shared : Json.Json <- S.lookup("sharedNames",component)
    uuid : Json.Json <- S.lookup("uuidKeys",component)
    row : Json.Json <- S.emit("scalar",[shape,Json.Str{component},Json.Str{suggested},Json.Boolean{segment && Bool.not(Doc.exists(uuid))},Json.Boolean{header},Json.Boolean{Doc.truth(shared)}])
    scalar_result(row,shape)

def scalar(raw: Json.Json, suggested: String, segment: Bool, header: Bool) -> S.Job<Json.Json>:
  do S.Job<Json.Json>:
    resolved : Json.Json <- S.resolve("schema",raw)
    scalar_node(resolved,suggested,segment,header)

def entries(+table: String, xs: List<&2,Json.Json>) -> S.Job<Unit>:
  match xs:
    case Json.Arr{Json.Str{name} <> value <> Nil{}} <> rest:
      do S.Job<Unit>:
        S.save(table,name,value)
        entries(table,rest)
    case _: S.Job.pure(Unit,Unit{})

def interleave(names: List<&2,Json.Json>, readers: List<&2,Json.Json>) -> List<&2,Json.Json>:
  match names readers:
    case name <> more reader <> rest: name <> reader <> interleave(more,rest)
    case _ _: readers

def steps(+children: List<&2,Json.Json>, +readers: List<&2,Json.Json>) -> List<&2,Json.Json>:
  Lex.select(List<&2,Json.Json>,Nat.is_gt(List.length(&2,Json.Json,readers),1n),
    _ => interleave(List.reverse(&2,Json.Json,children),readers),_ => List.append(&2,Json.Json,children,readers))

def record(+name: String, output: Json.Json, children: List<&2,Json.Json>) -> S.Job<Json.Json>:
  match output:
    case Json.Arr{+codec <> Json.Arr{writers} <> Json.Arr{readers} <> Nil{}}:
      do S.Job<Json.Json>:
        entries("writers",writers)
        S.save("readerSteps",name,Json.Arr{steps(children,readers)})
        S.save("codecs",name,codec)
        return Json.Arr{[Json.Str{name},codec]}
    case _: S.fail(Json.Json,"Invalid JSON codec description")

@unsafe
def readers(items: List<&2,Json.Json>) -> S.Job<Unit>:
  match items:
    case Nil{}: S.Job.pure(Unit,Unit{})
    case Json.Str{name} <> tail:
      do S.Job<Unit>:
        include_reader(name)
        readers(tail)
    case entry <> tail:
      do S.Job<Unit>:
        entries("readers",[entry])
        readers(tail)

@unsafe
def include_reader(+name: String) -> S.Job<Unit>:
  do S.Job<Unit>:
    items : Json.Json <- S.lookup("readerSteps",name)
    S.save("readerSteps",name,Json.Null{})
    readers(Doc.items(items))

def simple(code: Json.Json) -> Json.Json:
  Json.Arr{[code,Json.Arr{[]},Json.Arr{[]}]}

def codec(kind: String, writer: String, reader: String) -> Json.Json:
  Json.Arr{[Json.Str{kind},Json.Str{writer},Json.Str{reader}]}

def emitted(tag: String, name: String, args: Doc.Fields) -> S.Job<Json.Json>:
  S.emit("json",[Json.Str{tag},Json.Str{name},Json.Obj{args}])

def keys_supported(xs: Doc.Fields, +allowed: List<&2,String>) -> Bool:
  match xs:
    case Nil{}: True{}
    case (key,_) <> rest: S.contains(allowed,key) && keys_supported(rest,allowed)

def annotation_keys() -> List<&2,String>:
  ["type","description","title","examples","example","default","deprecated"]

def extra_name(fuel: Nat, +props: Json.Json, +name: String) -> String:
  match fuel:
    case 0n: name
    case 1n+n: Lex.select(String,Doc.exists(Doc.get(props,name)),_ => extra_name(n,props,name ++ "_"),_ => name)

def additional(v: Json.Json) -> Bool:
  match v:
    case Json.Obj{_}: True{}
    case Json.Boolean{_}: True{}
    case _: False{}

def required(xs: List<&2,Json.Json>, +keys: List<&2,String>) -> Bool:
  match xs:
    case Nil{}: True{}
    case Json.Str{s} <> rest: S.contains(keys,s) && required(rest,keys)
    case _: False{}

type Inputs is Data:
  Inputs{fields: List<&2,Json.Json>, children: List<&2,Json.Json>}

@unsafe
def properties(xs: Doc.Fields, +req: List<&2,Json.Json>, +name: String, +parents: List<&2,String>) -> S.Job<Inputs>:
  match xs:
    case Nil{}: S.Job.pure(Inputs,Inputs{[],[]})
    case (+key,+spec) <> tail:
      do S.Job<Inputs>:
        +child : Json.Json <- node(spec,name ++ Names.type_name(key),parents)
        more : Inputs <- properties(tail,req,name,parents)
        return prepend(more,Json.Arr{[Json.Str{key},Json.Boolean{Doc.contains(req,key)},S.at(child,1n),Doc.get(spec,"description")]},S.at(child,0n))

def prepend(more: Inputs, field: Json.Json, name: Json.Json) -> Inputs:
  Inputs{fields,children} = more
  Inputs{field <> fields,name <> children}

def object(v: Json.Json) -> Bool:
  match v:
    case Json.Obj{_}: True{}
    case _: False{}

def emit_record(inputs: Inputs, +extra: Json.Json, +props: Json.Json, +name: String, closed: Bool, description: Json.Json) -> S.Job<Json.Json>:
  Inputs{fields,children} = inputs
  +is_extra = Doc.exists(extra)
  +label = extra_name(Nat.add(List.length(&2,Sigma<&2,&2,String,_ => Json.Json>,S.fields(props)),1n),props,"extra")
  do S.Job<Json.Json>:
    out : Json.Json <- emitted("record",name,[("fields",Json.Arr{fields}),("extra",S.at(extra,1n)),("label",Json.Str{label}),("closed",Json.Boolean{closed}),("description",description)])
    record(name,out,List.append(&2,Json.Json,children,Text.choose(List<&2,Json.Json>,is_extra,[S.at(extra,0n)],[])))

@unsafe
def mapping(+name: String, +shape: Json.Json, +parents: List<&2,String>, description: Json.Json) -> S.Job<Json.Json>:
  +props = Doc.get(shape,"properties")
  +fields = S.fields(props)
  +req = Doc.items(Doc.get(shape,"required"))
  +extra = Maybe.default(&2,Json.Json,Json.field(shape,"additionalProperties"),Json.Boolean{True{}})
  +closed = Equal.equal(extra,Json.Boolean{False{}})
  Lex.select(S.Job<Json.Json>,List.is_empty(&2,Sigma<&2,&2,String,_ => Json.Json>,fields) && List.is_empty(&2,Json.Json,req) && Bool.not(closed),_ =>
    do S.Job<Json.Json>:
      +child : Json.Json <- node(Text.choose(Json.Json,Equal.equal(extra,Json.Boolean{True{}}),S.empty(),extra),name ++ "Entry",parents)
      out : Json.Json <- emitted("map",name,[("child",S.at(child,1n))])
      record(name,out,[S.at(child,0n)]),_ =>
    do S.Job<Json.Json>:
      S.require(required(req,S.keys(fields)) && additional(extra),name ++ ": unsupported JSON object properties")
      inputs : Inputs <- properties(fields,req,name,parents)
      child : Json.Json <- Lex.select(S.Job<Json.Json>,object(extra),_ => node(extra,name ++ "ExtraValue",parents),_ => S.Job.pure(Json.Json,Json.Null{}))
      emit_record(inputs,child,props,name,closed,description))

def scalar_wire(+s: String) -> Bool:
  S.contains(["string","boolean","integer","number"],s)

def unique_key(+item: Json.Json, +name: String) -> S.Job<String>:
  do S.Job<String>:
    +resolved : Json.Json <- S.resolve("schema",item)
    +wire : String = S.string(S.at(resolved,1n),"type")
    S.require(S.contains(["string","boolean","integer"],wire),name ++ ": uniqueItems requires JSON equality for '" ++ wire ++ "'")
    codec : Json.Json <- scalar_node(resolved,name ++ "Item",False{},False{})
    +show : String = Doc.text(S.at(codec,1n))
    return Text.choose(String,String.eq(wire,"integer"),"x => Contract.integer_key(" ++ show ++ "(x))",show)

@unsafe
def array(+name: String, +shape: Json.Json, parents: List<&2,String>) -> S.Job<Json.Json>:
  +item = Maybe.default(&2,Json.Json,Json.field(shape,"items"),S.empty())
  do S.Job<Json.Json>:
    +child : Json.Json <- node(item,name ++ "Item",parents)
    key : String <- Lex.select(S.Job<String>,Doc.truth(Doc.get(shape,"uniqueItems")),_ => unique_key(item,name),_ => S.Job.pure(String,""))
    out : Json.Json <- emitted("array",name,[("child",S.at(child,1n)),("schema",shape),("key",Json.Str{key})])
    record(name,out,[S.at(child,0n)])

@unsafe
def alternatives(xs: List<&2,Json.Json>, +name: String, +parents: List<&2,String>) -> S.Job<Inputs>:
  match xs:
    case Json.Arr{wire <> spec <> Json.Str{+suffix} <> Nil{}} <> tail:
      do S.Job<Inputs>:
        +child : Json.Json <- node(spec,name ++ "As" ++ suffix ++ "Value",parents)
        more : Inputs <- alternatives(tail,name,parents)
        return prepend(more,Json.Arr{[wire,Json.Str{suffix},S.at(child,1n)]},S.at(child,0n))
    case _: S.Job.pure(Inputs,Inputs{[],[]})

def emit_union(arms: Inputs, key: Json.Json, +name: String) -> S.Job<Json.Json>:
  Inputs{rows,children} = arms
  do S.Job<Json.Json>:
    out : Json.Json <- emitted("union",name,[("key",key),("arms",Json.Arr{rows})])
    record(name,out,children)

@unsafe
def base(+name: String, +raw: Json.Json, +shape: Json.Json, +parents: List<&2,String>, description: Json.Json) -> S.Job<Json.Json>:
  +kind = S.string(shape,"type")
  +fields = S.fields(shape)
  Lex.select(S.Job<Json.Json>,String.eq(kind,"null") && keys_supported(fields,["type"]),_ => record(name,simple(codec("Unit","Contract.json_null","Contract.read_null")),[]),_ =>
    Lex.select(S.Job<Json.Json>,scalar_wire(kind),_ =>
      do S.Job<Json.Json>:
        child : Json.Json <- scalar(raw,name,False{},False{})
        out : Json.Json <- emitted("scalar",name,[("wire",Json.Str{kind}),("child",child)])
        record(name,out,[]),_ =>
      Lex.select(S.Job<Json.Json>,String.eq(kind,"array") && keys_supported(fields,List.append(&2,String,annotation_keys(),["items","minItems","maxItems","uniqueItems"])),
        _ => array(name,shape,parents),_ =>
        do S.Job<Json.Json>:
          S.require(String.eq(kind,"object") && keys_supported(fields,List.append(&2,String,annotation_keys(),["properties","required","additionalProperties"])),
            name ++ ": unsupported JSON schema (type='" ++ kind ++ "', keywords=" ++ String.join(S.keys(fields),", ") ++ ")")
          mapping(name,shape,parents,description))))

@unsafe
def union(+name: String, raw: Json.Json, +shape: Json.Json, +parents: List<&2,String>, description: Json.Json) -> S.Job<Json.Json>:
  do S.Job<Json.Json>:
    +choices : Json.Json <- S.resolve("union",shape)
    +arms : List<&2,Json.Json> = Doc.items(S.at(choices,1n))
    Lex.select(S.Job<Json.Json>,List.is_empty(&2,Json.Json,arms),_ => base(name,raw,shape,parents,description),_ =>
      do S.Job<Json.Json>:
        inputs : Inputs <- alternatives(arms,name,parents)
        emit_union(inputs,S.at(choices,0n),name))

@unsafe
def nonempty(+name: String, raw: Json.Json, +shape: Json.Json, +parents: List<&2,String>, description: Json.Json) -> S.Job<Json.Json>:
  do S.Job<Json.Json>:
    +branch : Json.Json <- S.emit("nullable",[shape])
    +allows : Bool = Doc.truth(S.at(branch,0n))
    +inner : Json.Json = S.at(branch,1n)
    Lex.select(S.Job<Json.Json>,allows || Bool.not(Equal.equal(inner,shape)),_ =>
      do S.Job<Json.Json>:
        +child : Json.Json <- node(inner,name ++ "Value",parents)
        +codec : Json.Json = S.at(child,1n)
        out : Json.Json <- Lex.select(S.Job<Json.Json>,allows,_ => emitted("maybe",name,[("child",codec)]),_ => S.Job.pure(Json.Json,simple(codec)))
        record(name,out,[S.at(child,0n)]),_ => union(name,raw,shape,parents,description))

@unsafe
def node(+raw: Json.Json, suggested: String, +parents: List<&2,String>) -> S.Job<Json.Json>:
  do S.Job<Json.Json>:
    +resolved : Json.Json <- S.resolve("schema",raw)
    +shape : Json.Json = S.at(resolved,1n)
    +name : String = named(resolved,suggested)
    S.require(Bool.not(S.contains(parents,name)),"Recursive JSON response schema " ++ name ++ " is unsupported")
    register("shapes",name,shape,"Conflicting JSON type ")
    +found : Json.Json <- S.lookup("codecs",name)
    Lex.select(S.Job<Json.Json>,Doc.exists(found),_ => S.Job.pure(Json.Json,Json.Arr{[Json.Str{name},found]}),_ =>
      Lex.select(S.Job<Json.Json>,Equal.equal(shape,S.empty()),_ => record(name,simple(codec("Json.Json","value => value","Contract.json_identity")),[]),
        _ => nonempty(name,raw,shape,name <> parents,S.at(resolved,2n))))
