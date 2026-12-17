import Base
import ../SqlMetadata/Projection.bend as Projection
import ../SqlSyntax/Declarations.bend as D
import ../SqlSyntax/Graph.bend as Graph
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

# One preparation sees one immutable source per resolved path. The alias
# belongs in the projection key because constructors and adapters use it.
type Cache is Data:
  Cache{masked: Doc.Fields, projections: Doc.Fields}

def Resolved() -> Data:
  Sigma<&2,&2,Cache,_ => Json.Json>

type Input is Data:
  Input{syntax: String, imports: Json.Json, sources: Json.Json, models: Json.Json}

def model(maybe: Maybe<&2, Json.Json>, +name: String) -> Json.Json:
  match maybe:
    case Some{fields}: Json.Arr{[Json.Str{name}, fields]}
    case None{}: Json.Str{"Unknown Gen/Db.bend model " ++ name ++ " in the migrated database"}

def definition(+record: Json.Json, name: String) -> Json.Json:
  match record:
    case Json.Arr{_}: record
    case _: Json.Str{"SQL record " ++ name ++ " must be a non-generic Bend Data type with one named-field constructor"}

def lookup(hit: Maybe<&2,Json.Json>, key: String, +path: String, text: String, name: String, alias: String, member: String, +masked: Doc.Fields, projections: Doc.Fields) -> Resolved:
  match hit:
    case Some{value}: (Cache{masked,projections},value)
    case None{}:
      +source = Doc.get(Json.Obj{masked},path)
      +code = Lex.select(String,Doc.exists(source),_ => Doc.text(source),_ => D.mask(Lex.Cursor{text,0n}))
      +record = definition(Projection.masked(code,member,alias ++ ".",Graph.contract(path)),name)
      (Cache{Doc.put(masked,path,Json.Str{code}),(key,record) <> projections},record)

def imported(+path: String, text: String, +name: String, alias: String, member: String, cache: Cache) -> Resolved:
  Cache{+masked,+projections} = cache
  +key = Json.quote(path) ++ name
  lookup(Json.field(Json.Obj{projections},key),key,path,text,name,alias,member,masked,projections)

def resolve(parts: String & String, +name: String, input: Input, +cache: Cache) -> Resolved:
  (+alias,+member) = parts
  Input{syntax,imports,sources,+models} = input
  +qualified = Bool.not(String.is_empty(member))
  +path = Doc.text(Doc.get(imports,alias))
  +source = Doc.get(sources,path)
  +table = String.ends_with(path,"/Gen/Types.bend") && Doc.exists(Doc.get(models,member))
  Lex.select(Resolved,qualified && (table || String.ends_with(path,"/Gen/Db.bend")),
    _ => (cache,model(Json.field(models,member),name)),_ =>
    Lex.select(Resolved,qualified && Doc.exists(source),
      _ => imported(path,Doc.text(source),name,alias,member,cache),
      _ => (cache,definition(Projection.local(syntax,name,"",False{}),name))))

def values(pair: Resolved) -> Json.Json:
  (_,data) = pair
  data

def next(pair: Resolved) -> Cache:
  (cache,_) = pair
  cache

def records(xs: List<&2, Json.Json>, +input: Input, cache: Cache, fields: Doc.Fields) -> Resolved:
  match xs:
    case Nil{}: (cache,Json.Obj{fields})
    case Json.Str{+name} <> rest:
      +pair = resolve(Text.split_first(name,'.'),name,input,cache)
      records(rest,input,next(pair),(name,values(pair)) <> fields)
    case _ <> rest: records(rest,input,cache,fields)
