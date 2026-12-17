import Base
import ./Lower.bend as Lower
import ./QueryCompile.bend as Compile
import ./Emit.bend as Emit
import ../Tooling/Host.bend as Host
import ../Tooling/JsonIO.bend as JsonIO
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

# Only the successful, location-independent result of compile_query is reusable.
# Lower recomputes captures, positions and the scope of preceding bindings.
def mode(value: Emit.Execution) -> String:
  match value:
    case Emit.Application{}: "app"
    case Emit.Session{}: "session"
    case Emit.Database{}: "db"
    case Emit.Statement{}: "stmt"

def hints(xs: List<&2,Compile.Hint>) -> List<&2,Json.Json>:
  match xs:
    case Nil{}: []
    case Compile.Hint{a,b,c,d,u32,kind} <> rest:
      Json.Arr{[Json.Boolean{a},Json.Boolean{b},Json.Boolean{c},Json.Boolean{d},Json.Boolean{u32},Json.Str{kind}]} <> hints(rest)

def fields(xs: List<&2,Text.Field>) -> List<&2,Json.Json>:
  match xs:
    case Nil{}: []
    case Text.Field{k,v} <> rest: Json.Arr{[Json.Str{k},Json.Str{v}]} <> fields(rest)

def strings(xs: List<&2,String>) -> List<&2,Json.Json>:
  match xs:
    case Nil{}: []
    case x <> rest: Json.Str{x} <> strings(rest)

def record(value: Maybe<&2,Compile.Record>) -> Json.Json:
  match value:
    case None{}: Json.Null{}
    case Some{Compile.Record{name,paths,conversions}}: Json.Arr{[Json.Str{name},Json.Arr{strings(paths)},Json.Arr{fields(conversions)}]}

def key(query: Lower.SourceQuery, version: U32) -> String:
  Lower.SourceQuery{Lower.Build{suffix,execution,constraints,inputs,projection,shared},sql} = query
  JsonIO.encode(Json.Arr{[Json.Str{U32.show(version)},Json.Str{sql},Json.Str{suffix},Json.Str{mode(execution)},
    Json.Boolean{constraints},Json.Arr{hints(inputs)},record(projection),shared]})

def file(ctx: Lower.Context, q: Lower.SourceQuery, directory: String) -> String:
  Lower.Context{_,name,_,_,_,_,_,_} = ctx
  Lower.SourceQuery{Lower.Build{suffix,_,_,_,_,_},_} = q
  directory ++ "/" ++ name ++ "_" ++ suffix

def decode(result: Result<&2,&2,String,Json.Json>, expected: String) -> Maybe<&2,Emit.Code>:
  match result:
    case Done{Json.Arr{Json.Str{actual} <> Json.Str{source} <> Json.Str{kind} <> Json.Str{row} <> Nil{}}}:
      Text.choose(Maybe<&2,Emit.Code>,String.eq(actual,expected),Some{Emit.Code{source,kind,row}},None{})
    case _: None{}

def read(+path: String, expected: String) -> IO(Maybe<&2,Emit.Code>):
  do IO<Maybe<&2,Emit.Code>>:
    found : Bool <- Host.is_file(path)
    Lex.select(IO(Maybe<&2,Emit.Code>),found,_ =>
      do IO<Maybe<&2,Emit.Code>>:
        value : String <- Host.read(path)
        return decode(Json.parse(value),expected),_ => do IO<Maybe<&2,Emit.Code>>: return None{})

def store(result: Compile.ResultOf(Emit.Code), path: String, identity: String) -> IO(Compile.ResultOf(Emit.Code)):
  match result:
    case Done{Emit.Code{+source,+kind,+row}}:
      do IO<Compile.ResultOf(Emit.Code)>:
        Host.write(path ++ ".used",JsonIO.encode(Json.Arr{[Json.Str{identity},Json.Str{source},Json.Str{kind},Json.Str{row}]}))
        return Done{Emit.Code{source,kind,row}}
    case Fail{err}: do IO<Compile.ResultOf(Emit.Code)>: return Fail{err}

def use(previous: Maybe<&2,Emit.Code>, path: String, identity: String,
        compile: Unit -> IO(Compile.ResultOf(Emit.Code))) -> IO(Compile.ResultOf(Emit.Code)):
  match previous:
    case Some{code}:
      do IO<Compile.ResultOf(Emit.Code)>:
        Host.write(path ++ ".used","")
        return Done{code}
    case None{}:
      do IO<Compile.ResultOf(Emit.Code)>:
        result : Compile.ResultOf(Emit.Code) <- compile(Unit{})
        store(result,path,identity)

def cached(dir: String, ctx: Lower.Context, +q: Lower.SourceQuery, version: U32,
           compile: Unit -> IO(Compile.ResultOf(Emit.Code))) -> IO(Compile.ResultOf(Emit.Code)):
  match dir:
    case SNil{}: compile(Unit{})
    case SCon{c,tail}:
      do IO<Compile.ResultOf(Emit.Code)>:
        +path : String = file(ctx,q,SCon{c,tail})
        +identity : String = key(q,version)
        previous : Maybe<&2,Emit.Code> <- read(path,identity)
        use(previous,path,identity,compile)

def lookup(ctx: Lower.Context, q: Lower.SourceQuery, version: U32,
           compile: Unit -> IO(Compile.ResultOf(Emit.Code))) -> IO(Compile.ResultOf(Emit.Code)):
  do IO<Compile.ResultOf(Emit.Code)>:
    dir : String <- Host.environment("BWF_QUERY_CACHE","")
    cached(dir,ctx,q,version,compile)
