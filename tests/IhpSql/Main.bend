import Base
import ./Query.bend as Q
import ./Runtime.bend as Runtime
import ../Metadata.bend as Db
import ../TypedSqlChecks/Analysis.bend as A
import ../Probe.bend as Probe
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/JsonEqual.bend as Equal
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Counts is Data:
  Counts{passed: Nat, gap: Nat, failed: Nat}

def line(v: Json.Json) -> String:
  match v:
    case Json.Number{n}: n
    case _: "?"

def match_count(ok: Bool, gap: Bool, p: Nat, g: Nat, f: Nat) -> Counts:
  match ok gap:
    case False{} _: Counts{p,g,Nat.add(f,1n)}
    case _ True{}: Counts{p,Nat.add(g,1n),f}
    case _ _: Counts{Nat.add(p,1n),g,f}

def count(ok: Bool, gap: Bool, counts: Counts) -> Counts:
  Counts{p,g,f} = counts
  match_count(ok,gap,p,g,f)

def printed(+c: Json.Json, +label: String, +ok: Bool, reason: String, counts: Counts) -> IO(Counts):
  +gap = Q.name(c,"gap")
  +known = Bool.not(String.is_empty(gap))
  do IO<Counts>:
    Lex.select(IO(Unit), Bool.not(ok), _ => IO.print("FAIL " ++ label ++ "\n" ++ reason), _ =>
      Lex.select(IO(Unit), known, _ => IO.print("GAP " ++ label ++ " | " ++ gap), _ => do IO<Unit>: return Unit{}))
    return count(ok,known,counts)

def shape_columns(xs: List<&2, Json.Json>) -> List<&2, Json.Json>:
  match xs:
    case Nil{}: []
    case Json.Arr{_ <> more} <> rest: Json.Arr{more} <> shape_columns(rest)
    case _ <> rest: Json.Null{} <> shape_columns(rest)

def analysis(+db: Db.Database, +c: Json.Json) -> IO(Bool):
  +sql = Q.name(c,"sql")
  do IO<Bool>:
    +description : Json.Json <- Db.describe(db,sql,Json.Arr{[]})
    +params : Json.Json = A.item(description,0n)
    +columns : Json.Json = A.item(description,1n)
    +facts : Json.Json <- Db.request(db,[Json.Str{"analysis"},Json.Str{sql},params,Json.Number{Nat.show(A.count(columns))}])
    +frozen : String = Doc.text(A.item(facts,0n))
    +expanded : Json.Json <- Db.describe(db,frozen,params)
    metadata : Bool = Equal.equal(params,A.item(expanded,0n)) &&
      Equal.equal(Json.Arr{shape_columns(Doc.items(columns))},Json.Arr{shape_columns(Doc.items(A.item(expanded,1n)))})
    +expected : Json.Json = Doc.get(c,"nullable")
    wanted : Json.Json = Text.choose(Json.Json,String.is_empty(Q.name(c,"gap")),expected,Json.Arr{[Json.Boolean{True{}},Json.Boolean{True{}}]})
    return metadata && String.contains(frozen,Q.name(c,"canonical")) &&
      (Bool.not(Doc.exists(expected)) || Equal.equal(Doc.get(A.item(facts,2n),"nullable"),wanted))

def canonical(+db: Db.Database, +c: Json.Json) -> IO(Bool):
  +wanted = Q.name(c,"canonical")
  Lex.select(IO(Bool), String.is_empty(wanted), _ => do IO<Bool>: return True{}, _ =>
    do IO<Bool>:
      row : Json.Json <- Db.request(db,[Json.Str{"analyze"},Doc.get(c,"sql"),Json.Arr{[]}])
      return String.contains(Doc.text(A.item(row,0n)),wanted))

def evaluate(+which: String, +c: Json.Json, +label: String, id: String, +project: Q.Project, +counts: Counts) -> IO(Counts):
  Q.Project{_,_,+db} = project
  Lex.select(IO(Counts), String.eq(which,"analysis"), _ =>
    do IO<Counts>:
      ok : Bool <- analysis(db,c)
      printed(c,label,ok,"Unexpected query expansion or nullability",counts), _ =>
    do IO<Counts>:
      +built : Q.Build <- Q.build(project,id,Q.definition("probe",c))
      ok : Bool <- Lex.select(IO(Bool), Q.verify(built,c), _ => canonical(db,c), _ => do IO<Bool>: return False{})
      printed(c,label,ok,Q.message(built),counts))

def run_cases(xs: List<&2, Json.Json>, +which: String, +project: Q.Project, +i: Nat, counts: Counts) -> IO(Counts):
  match xs:
    case Nil{}:
      do IO<Counts>:
        return counts
    case +c <> rest:
      +label = which ++ ":" ++ line(Doc.get(c,"line")) ++ " " ++ Q.name(c,"name")
      do IO<Counts>:
        next : Counts <- evaluate(which,c,label,which ++ "-" ++ Nat.show(i),project,counts)
        run_cases(rest,which,project,Nat.add(i,1n),next)

def summary(counts: Counts) -> IO(Unit):
  Counts{p,g,f} = counts
  IO.print("RESULT " ++ Nat.show(p) ++ " " ++ Nat.show(g) ++ " " ++ Nat.show(f))

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> +root <> tmp <> +group <> +tool <> Nil{}:
      do IO<Unit>:
        dir : String <- Host.canonical_path(tmp)
        +url : String <- Host.environment("DATABASE_URL","")
        Probe.expect(Bool.not(String.is_empty(url)),"Missing private IHP test database")
        data : String <- Host.read(root ++ "/tests/fixtures/ihp_typed_sql/" ++ group ++ ".json")
        doc : Json.Json <- Probe.parse(Json.parse(data))
        +cases : List<&2, Json.Json> = Doc.items(doc)
        +project : Q.Project = Q.Project{root,dir,Db.Database{tool,url}}
        Lex.select(IO(Unit), String.eq(group,"runtime"), _ =>
          do IO<Unit>:
            Runtime.run(cases,project,tool,url)
            summary(Counts{List.length(&2, Json.Json,cases),0n,0n}), _ =>
          do IO<Unit>:
            counts : Counts <- run_cases(cases,group,project,0n,Counts{0n,0n,0n})
            summary(counts))
    case _: IO.die(Unit,1,"Expected project, scratch directory, fixture group and metadata tool")

def main() -> IO(Unit):
  do IO<Unit>:
    argv : List<String> <- IO.args()
    run(argv)
