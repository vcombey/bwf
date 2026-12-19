import Base
import ../Tooling/Channel.bend as C
import ../Tooling/Document.bend as Doc
import ../Tooling/JsonIO.bend as JsonIO
import ../../libs/json/Json.bend as Json

type State is Type:
  State{graph: C.Channel, emitter: C.Channel, tables: Doc.Fields}

def ResultOf(-A: Type) -> Type:
  Result<&1,&1,String,A>

type Job<-A: Type> is Type:
  Job{action: State -> IO(State & ResultOf(A))}

def Job.run(-A: Type, job: Job<A>, state: State) -> IO(State & ResultOf(A)):
  Job{action} = job
  action(state)

def Job.pure(-A: Type, value: A) -> Job<A>:
  Job{state => do IO<State & ResultOf(A)>: return (state,Done{value})}

def fail(-A: Type, error: String) -> Job<A>:
  Job{state => do IO<State & ResultOf(A)>: return (state,Fail{error})}

def chain(-A: Type, -B: Type, result: ResultOf(A), state: State, next: A -> Job<B>) -> IO(State & ResultOf(B)):
  match result:
    case Done{v}: Job.run(B,next(v),state)
    case Fail{e}:
      do IO<State & ResultOf(B)>:
        return (state,Fail{e})

def continued(-A: Type, -B: Type, first: State & ResultOf(A), next: A -> Job<B>) -> IO(State & ResultOf(B)):
  (state,result) = first
  chain(A,B,result,state,next)

def Job.bind(-A: Type, -B: Type, job: Job<A>, next: A -> Job<B>) -> Job<B>:
  Job{state =>
    do IO<State & ResultOf(B)>:
      result : State & ResultOf(A) <- Job.run(A,job,state)
      continued(A,B,result,next)}

def fields(v: Json.Json) -> Doc.Fields:
  match v:
    case Json.Obj{rows}: rows
    case _: []

def entries(xs: Doc.Fields) -> List<&2,Json.Json>:
  match xs:
    case Nil{}: []
    case (key,v) <> rest: Json.Arr{[Json.Str{key},v]} <> entries(rest)

def values(xs: Doc.Fields) -> List<&2,Json.Json>:
  match xs:
    case Nil{}: []
    case (_,v) <> rest: v <> values(rest)

def store(state: State, key: String, val: Json.Json) -> State:
  State{graph,emitter,tables} = state
  State{graph,emitter,Doc.put(tables,key,val)}

def put(key: String, val: Json.Json) -> Job<Unit>:
  Job{state => do IO<State & ResultOf(Unit)>: return (store(state,key,val),Done{Unit{}})}

def get(state: State, name: String) -> State & ResultOf(Json.Json):
  State{graph,emitter,+tables} = state
  (State{graph,emitter,tables},Done{Doc.get(Json.Obj{tables},name)})

def table(name: String) -> Job<Json.Json>:
  Job{state => do IO<State & ResultOf(Json.Json)>: return get(state,name)}

def save(+table_name: String, key: String, value: Json.Json) -> Job<Unit>:
  do Job<Unit>:
    previous : Json.Json <- table(table_name)
    put(table_name,Json.Obj{Doc.put(fields(previous),key,value)})

def lookup(name: String, key: String) -> Job<Json.Json>:
  do Job<Json.Json>:
    data : Json.Json <- table(name)
    return Doc.get(data,key)

def decode(response: Result<&2,&2,String,Json.Json>) -> ResultOf(Json.Json):
  match response:
    case Done{Json.Arr{Json.Str{"ok"} <> value <> Nil{}}}: Done{value}
    case Done{Json.Arr{Json.Str{"error"} <> Json.Str{error} <> Nil{}}}: Fail{error}
    case _: Fail{"OpenAPI compiler disconnected"}

def returned(reply: C.Channel & String, other: C.Channel, tables: Doc.Fields, schema: Bool) -> State & ResultOf(Json.Json):
  (worker,line) = reply
  match schema:
    case True{}: (State{worker,other,tables},decode(Json.parse(line)))
    case False{}: (State{other,worker,tables},decode(Json.parse(line)))

def exchange(worker: C.Channel, other: C.Channel, tables: Doc.Fields, graph: Bool, args: List<&2,Json.Json>) -> IO(State & ResultOf(Json.Json)):
  do IO<State & ResultOf(Json.Json)>:
    msg : String = JsonIO.encode(Json.Arr{args})
    reply : C.Channel & String <- C.exchange(worker,msg)
    return returned(reply,other,tables,graph)

def run_request(schema: Bool, state: State, args: List<&2,Json.Json>) -> IO(State & ResultOf(Json.Json)):
  match schema state:
    case True{} State{graph,code,tables}: exchange(graph,code,tables,True{},args)
    case False{} State{graph,code,tables}: exchange(code,graph,tables,False{},args)

def emit(name: String, args: List<&2,Json.Json>) -> Job<Json.Json>:
  Job{state => run_request(False{},state,Json.Str{name} <> args)}

def graph(name: String, args: List<&2,Json.Json>) -> Job<Json.Json>:
  Job{state => run_request(True{},state,Json.Str{name} <> args)}

# Record actual schema resolutions. A $ref in an example or a parameter
# with the same name as a schema must not suppress a standalone model.
def remember_schema(command: String, result: Json.Json) -> Job<Unit>:
  match command result:
    case "schema" Json.Arr{Json.Str{name} <> _}: save("resolvedSchemas",name,Json.Boolean{True{}})
    case _ _: Job.pure(Unit,Unit{})

def resolve(+name: String, raw: Json.Json) -> Job<Json.Json>:
  do Job<Json.Json>:
    legacy : Json.Json <- table("legacy")
    +result : Json.Json <- graph(name,[raw,legacy])
    remember_schema(name,result)
    return result

def require(ok: Bool, message: String) -> Job<Unit>:
  match ok:
    case True{}: Job.pure(Unit,Unit{})
    case False{}: fail(Unit,message)

def at(row: Json.Json, i: Nat) -> Json.Json:
  Maybe.default(&2,Json.Json,List.get(&2,Json.Json,Doc.items(row),i),Json.Null{})

def string(row: Json.Json, key: String) -> String:
  Doc.text(Doc.get(row,key))

def empty() -> Json.Json:
  Json.Obj{[]}

def contains(xs: List<&2,String>, key: String) -> Bool:
  List.contains(~String,~String.eq,xs,key)

def keys(xs: Doc.Fields) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case (key,_) <> rest: key <> keys(rest)

def bool_default(value: Json.Json, fallback: Bool) -> Bool:
  match value:
    case Json.Boolean{b}: b
    case _: fallback
