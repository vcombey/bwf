import Base
import ./Query.bend as Q
import ../Probe.bend as Probe
import ../TypedSqlChecks/Analysis.bend as A
import ../../scripts/SqlMetadata/Client.bend as Db
import ../../scripts/SqlSyntax/Parser.bend as P
import ../../scripts/Tooling/Channel.bend as Channel
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/JsonEqual.bend as Equal
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def string(v: Json.Json) -> IO(Json.Json):
  match v:
    case Json.Str{_}:
      do IO<Json.Json>:
        return v
    case _: IO.die(Json.Json,1,"Expected a quoted runtime parameter")

def value(result: P.Parameter) -> IO(Json.Json):
  P.Parameter{+expr,_} = result
  +prefix = Text.choose(String,String.starts_with(expr,"Sql.Uuid{"),"Sql.Uuid{","Sql.Integer{")
  +unwrapped = String.starts_with(expr,prefix)
  text = Lex.select(String,unwrapped,_ =>
    +body = String.drop(expr,String.length(prefix))
    String.take(body,Nat.sub(String.length(body),Text.choose(Nat,String.ends_with(body,", Unit{}}"),9n,1n))),_ => expr)
  do IO<Json.Json>:
    Probe.expect(Bool.not(unwrapped) || String.ends_with(expr,"}"),"Invalid runtime parameter " ++ expr)
    v : Json.Json <- Probe.parse(Json.parse(text))
    string(v)

def arguments(xs: List<&2, P.Parameter>) -> IO(List<&2, Json.Json>):
  match xs:
    case Nil{}:
      do IO<List<&2, Json.Json>>:
        return []
    case h <> rest:
      do IO<List<&2, Json.Json>>:
        v : Json.Json <- value(h)
        tail : List<&2, Json.Json> <- arguments(rest)
        return v <> tail

def query(q: P.Query, +c: Json.Json) -> Db.Session<Unit>:
  P.Query{_,_,P.Body{tokens,args,_},_,_,_} = q
  +sql = String.join(tokens,"")
  do Db.Session<Unit>:
    values : List<&2, Json.Json> <- Db.lift(List<&2, Json.Json>,arguments(args))
    desc : Json.Json <- Db.ask([Json.Str{"describe"},Json.Str{sql},Json.Arr{[]},Json.Boolean{True{}}])
    +params : Json.Json = A.item(desc,0n)
    expanded : Json.Json <- Db.ask([Json.Str{"analyze"},Json.Str{sql},params])
    _ : Json.Json <- Db.ask([Json.Str{"describe"},A.item(expanded,0n),params,Json.Boolean{True{}}])
    actual : Json.Json <- Db.ask([Json.Str{"prepared"},Json.Arr{values}])
    Db.lift(Unit,Probe.expect(Equal.equal(actual,Doc.get(c,"rows")), "Incorrect PostgreSQL rows for " ++ Q.name(c,"name")))

def group(queries: List<&2, P.Query>, cases: List<&2, Json.Json>) -> Db.Session<Unit>:
  match queries cases:
    case Nil{} Nil{}: Db.Session.pure(Unit,Unit{})
    case q <> tail c <> more:
      do Db.Session<Unit>:
        query(q,c)
        group(tail,more)
    case _ _: Db.lift(Unit,IO.die(Unit,1,"Runtime SQL count differs from the fixture"))

def parsed(scan: P.Queries, cases: List<&2, Json.Json>) -> Db.Session<Unit>:
  match scan:
    case P.Queries{queries}: group(queries,cases)
    case P.Failure{_,msg}: Db.lift(Unit,IO.die(Unit,1,msg))

def accepted(build: Q.Build) -> IO(Unit):
  match build:
    case Q.Accepted{}:
      do IO<Unit>:
        return Unit{}
    case Q.Rejected{err}: IO.die(Unit,1,err)

@unsafe
def batches(+xs: List<&2, Json.Json>, +project: Q.Project, +index: Nat) -> Db.Session<Unit>:
  match xs:
    case Nil{}: Db.Session.pure(Unit,Unit{})
    case _:
      +cases = List.take(&2,Json.Json,xs,12n)
      +src = Q.definitions(cases,0n)
      do Db.Session<Unit>:
        built : Q.Build <- Db.lift(Q.Build,Q.build(project,"runtime-" ++ Nat.show(index),src))
        Db.lift(Unit,accepted(built))
        parsed(P.source_scan(src,Lex.Cursor{src,0n},[]),cases)
        Db.lift(Unit,IO.print("PASS " ++ Nat.show(List.length(&2,Json.Json,cases)) ++ " Bend compile and PostgreSQL runtime assertions"))
        batches(List.drop(&2,Json.Json,xs,12n),project,Nat.add(index,1n))

def done(reply: Channel.Channel & Unit) -> IO(Unit):
  (worker,_) = reply
  Channel.close(worker)

def run(cases: List<&2, Json.Json>, project: Q.Project, tool: String, url: String) -> IO(Unit):
  action : Db.Session<Unit> = do Db.Session<Unit>:
    _ : Json.Json <- Db.ask([Json.Str{"exec"},Json.Str{"set time zone 'UTC'"}])
    batches(cases,project,0n)
  do IO<Unit>:
    worker : Channel.Channel <- Db.open(tool,url)
    reply : Channel.Channel & Unit <- Db.Session.run(Unit,action,worker)
    done(reply)
