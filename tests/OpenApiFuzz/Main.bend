import Base
import ./Generator.bend as G
import ./Oracle.bend as Oracle
import ./Routes.bend as Routes
import ../Probe.bend as Probe
import ../OpenApiTests/Client.bend as Api
import ../OpenApiTests/Codecs.bend as Codecs
import ../OpenApiTests/Samples.bend as Samples
import ../../scripts/Tooling/Channel.bend as C
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/JsonFile.bend as JF
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as J

def rejection(reply: Api.Answer, +reason: String) -> IO(Unit):
  match reply:
    case Api.Error{+msg}: Probe.expect(String.contains(String.to_lower(msg),String.to_lower(reason)),"Unexpected schema diagnostic " ++ msg ++ ", expected " ++ reason)
    case _: IO.die(Unit,1,"Accepted an invalid OpenAPI schema")

@unsafe
def rejected(rows: List<&2,J.Json>, worker: C.Channel) -> IO(C.Channel):
  match rows:
    case Nil{}:
      do IO<C.Channel>:
        return worker
    case +row <> rest:
      do IO<C.Channel>:
        response : C.Channel & Api.Answer <- Api.ask(worker,"compile",[Samples.model("S",Api.at(row,0n))])
        inspect_rejection(response,Doc.text(Api.at(row,1n)),rest)

def inspect_rejection(response: C.Channel & Api.Answer, reason: String, rest: List<&2,J.Json>) -> IO(C.Channel):
  (worker,answer) = response
  do IO<C.Channel>:
    rejection(answer,reason)
    rejected(rest,worker)

def tested(result: C.Channel & Api.Answer, count: Nat, seed: U32) -> IO(C.Channel):
  (worker,answer) = result
  do IO<C.Channel>:
    Routes.test(answer,count,seed)
    return worker

def codec(result: C.Channel & Api.Answer) -> IO(C.Channel):
  (worker,answer) = result
  do IO<C.Channel>:
    value : J.Json <- Api.success(answer)
    +source : String = Doc.text(Api.at(value,0n))
    Probe.expect(String.contains(source,"def read_json_") && String.contains(source,"def json_"),"Missing generated codecs")
    return worker

@unsafe
def generate(n: Nat, +i: Nat, +runtime: Nat, +seed: U32, worker: C.Channel, +rows: List<&2,J.Json>) -> IO(List<&2,J.Json>):
  match n:
    case 0n:
      do IO<List<&2,J.Json>>:
        C.close(worker)
        return List.reverse(&2,J.Json,rows)
    case 1n+left:
      generated(G.specimen(4n,seed),left,i,runtime,seed,worker,rows)

@unsafe
def generated(sample: G.Sample, left: Nat, +i: Nat, +runtime: Nat, +seed: U32, worker: C.Channel, +rows: List<&2,J.Json>) -> IO(List<&2,J.Json>):
  G.Sample{+schema,v} = sample
  +name = G.field(G.next(seed)) ++ "/model~" ++ Nat.show(i)
  row : J.Json = J.Arr{[J.Str{name},schema,J.Arr{[v]},J.Arr{[]}]}
  do IO<List<&2,J.Json>>:
    reply : C.Channel & Api.Answer <- Api.ask(worker,"compile",[Samples.model(name,schema)])
    next : C.Channel <- codec(reply)
    generate(left,Nat.add(i,1n),runtime,G.next(seed),next,Text.choose(List<&2,J.Json>,Nat.is_lt(i,runtime),row <> rows,rows))

def probes(xs: List<&2,J.Json>, +i: Nat, +schema: J.Json) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case +v <> rest: Samples.payload(i,v,Oracle.accepts(schema,v)) <> probes(rest,i,schema)

def append(a: List<&2,String>, b: List<&2,String>) -> List<&2,String>:
  List.append(&2,String,a,b)

def decimals(+i: Nat) -> List<&2,String>:
  Samples.values([J.Number{"1.0000000000000000000000000000001"},J.Number{"-1e-3000"},J.Number{"1e+3000"}],i,True{})

def batch(xs: List<&2,J.Json>, +i: Nat, +seed: U32, names: List<&2,String>, schemas: Doc.Fields, cases: List<&2,String>) -> List<&2,String>:
  match xs:
    case Nil{}: Samples.header(List.reverse(&2,String,names),schemas,"3.1.0") <> cases
    case +row <> rest:
      +name = Doc.text(Api.at(row,0n))
      +s = Api.at(row,1n)
      +good = Api.at(row,2n)
      more = append(Samples.basic(i,Api.at(good,0n)),append(probes(Oracle.probes(seed),i,s),
        append(Samples.values(Doc.items(good),i,True{}),append(Samples.values(Doc.items(Api.at(row,3n)),i,False{}),
          Text.choose(List<&2,String>,String.eq(name,"decimal"),decimals(i),[])))))
      batch(rest,Nat.add(i,1n),G.next(seed),name <> names,(name,s) <> schemas,append(cases,more))

@unsafe
def batches(xs: List<&2,J.Json>, +seed: U32, +root: String, +tmp: String, total: Nat) -> IO(Unit):
  match xs:
    case Nil{}: IO.print("PASS " ++ Nat.show(total) ++ " runtime codec cases")
    case head <> +rest:
      +rows = batch(head <> List.take(&2,J.Json,rest,2n),0n,seed,[],[],[])
      +path = tmp ++ "/cases.jsonl"
      do IO<Unit>:
        Host.write(path,String.join(rows,"\n"))
        Codecs.run(root,tmp,path)
        batches(List.drop(&2,J.Json,rest,2n),G.next(seed),root,tmp,Nat.add(total,Nat.sub(List.length(&2,String,rows),1n)))

type Options is Data:
  Options{seed: U32, count: Nat, sample: Nat, generate_only: Bool}

def run(+root: String, +tmp: String, options: Options) -> IO(Unit):
  Options{+seed,+count,+sample,+only} = options
  +dir = root ++ "/tests/OpenApiFuzz/"
  do IO<Unit>:
    Probe.expect(Nat.is_lt(0n,count) && (only || Nat.is_le(sample,count)),"Invalid schema count or runtime sample")
    Routes.yaml(root,tmp,"on: off\nactive: true\nstamp: 2026-01-31\n",J.Obj{[("on",J.Str{"off"}),("active",J.Boolean{True{}}),("stamp",J.Str{"2026-01-31"})]})
    Routes.yaml(root,tmp,"[010, 0o10, 0x10, 1e3]",J.Arr{[J.Number{"10"},J.Number{"8"},J.Number{"16"},J.Number{"1000"}]})
    bad : J.Json <- JF.read(dir ++ "rejections.json")
    start : C.Channel <- Api.start(root)
    worker : C.Channel <- rejected(Doc.items(bad),start)
    doc : J.Json <- JF.read(dir ++ "routes.json")
    route : C.Channel & Api.Answer <- Api.ask(worker,"compile",[doc])
    checked : C.Channel <- tested(route,count,seed)
    models : List<&2,J.Json> <- generate(count,0n,sample,seed,checked,[])
    IO.print("PASS seed=" ++ U32.show(seed) ++ " " ++ Nat.show(count) ++ " generated contracts")
    Lex.select(IO(Unit),only,_ => do IO<Unit>: return Unit{},_ =>
      do IO<Unit>:
        fixed : J.Json <- JF.read(dir ++ "boundaries.json")
        batches(List.append(&2,J.Json,models,Doc.items(fixed)),seed,root,tmp,0n))

def number(value: Maybe<&2,Nat>) -> IO(Nat):
  match value:
    case Some{n}:
      do IO<Nat>:
        return n
    case _: IO.die(Nat,2,"Expected a nonnegative integer")

def seed_digits(text: String, acc: U32) -> IO(U32):
  match text:
    case SNil{}:
      do IO<U32>:
        return acc
    case SCon{+c,rest}: Lex.select(IO(U32),Char.is_digit(c),
      _ => seed_digits(rest,U32.add(U32.mul(acc,10),U32.sub(Char.to_u32(c),48))),
      _ => IO.die(U32,2,"Expected an integer seed"))

def seed_value(+text: String) -> IO(U32):
  +digits = Text.choose(String,String.starts_with(text,"-") || String.starts_with(text,"+"),String.drop(text,1n),text)
  Lex.select(IO(U32),String.is_empty(digits),_ => IO.die(U32,2,"Expected an integer seed"),_ => seed_digits(digits,0))

@unsafe
def options(args: List<String>, seed: U32, count: Nat, sample: Nat, only: Bool) -> IO(Options):
  match args:
    case Nil{}:
      do IO<Options>:
        return Options{seed,count,sample,only}
    case "--generate-only" <> rest: options(rest,seed,count,sample,True{})
    case "--seed" <> value <> rest:
      do IO<Options>:
        next : U32 <- seed_value(value)
        options(rest,next,count,sample,only)
    case flag <> value <> rest:
      do IO<Options>:
        n : Nat <- number(Nat.read(value))
        option(flag,n,rest,seed,count,sample,only)
    case _: IO.die(Options,2,"Invalid fuzz arguments")

def option(flag: String, n: Nat, rest: List<String>, seed: U32, count: Nat, sample: Nat, only: Bool) -> IO(Options):
  match flag:
    case "--schemas": options(rest,seed,n,sample,only)
    case "--bend-schemas": options(rest,seed,count,n,only)
    case "--native": options(rest,seed,count,n,only)
    case _: IO.die(Options,2,"Unsupported fuzz flag")

def cli(args: List<String>) -> IO(Unit):
  match args:
    case _ <> root <> tmp <> flags:
      do IO<Unit>:
        opts : Options <- options(flags,1729,128n,5n,False{})
        run(root,tmp,opts)
    case _: IO.die(Unit,2,"Expected project and scratch directory")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    cli(args)
