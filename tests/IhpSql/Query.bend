import Base
import ../../scripts/Stage/Session.bend as Session
import ../Metadata.bend as Db
import ../Probe.bend as Probe
import ../../scripts/SqlSyntax/Parser.bend as P
import ../../scripts/SqlSyntax/Module.bend as Module
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Paths.bend as Paths
import ../../scripts/Tooling/SourceText.bend as Source
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def name(+c: Json.Json, key: String) -> String:
  Doc.text(Doc.get(c,key))

def definition(label: String, +c: Json.Json) -> String:
  +kind = "Result<&2, &2, String, " ++ name(c,"type") ++ ">"
  "def " ++ label ++ "(db: String" ++ name(c,"params") ++ ") -> IO(" ++ kind ++ "):\n  do IO<" ++ kind ++ ">:\n    actual <- sql(db) \"\"\"\n      " ++
    name(c,"sql") ++ "\n    \"\"\"\n    return actual\n\n"

def definitions(xs: List<&2, Json.Json>, +n: Nat) -> String:
  match xs:
    case Nil{}: ""
    case h <> tail: definition("query_" ++ Nat.show(n),h) ++ definitions(tail,Nat.add(n,1n))

type Project is Data:
  Project{root: String, dir: String, db: Db.Database}

type Build is Data:
  Accepted{}
  Rejected{log: String}

def completed(result: U32 & (String & String)) -> Build:
  match result:
    case (0, _): Accepted{}
    case (_, (out, err)): Rejected{out ++ err}

def check(response: Json.Json, +entry: String, root: String) -> IO(Build):
  match response:
    case Json.Obj{("ok",Json.Arr{Json.Str{source} <> _}) <> Nil{}}:
      do IO<Build>:
        # Compiling a stub still checks every definition. --check-only also
        # requires the absence of foreign effects, which SQL uses by design.
        Host.write(entry,source ++ "\n\ndef main() -> Unit:\n  Unit{}\n")
        result : U32 & (String & String) <- Probe.command(root ++ "/.bwf/toolchains/2.0.41/bin/bend",[entry,"-o",entry ++ ".js"],"")
        return completed(result)
    case _:
      do IO<Build>:
        return Rejected{Doc.text(Doc.get(response,"error"))}

def stage(scan: Module.Scan, params: Project, +dir: String, +entry: String, source: String) -> IO(Build):
  Module.Scan{syntax,records} = scan
  Project{+root, _, Db.Database{tool,url}} = params
  +libs = root ++ "/libs"
  aliases : Json.Json = Json.Obj{[("Sql",Json.Str{libs ++ "/sql/Sql.bend"}),("Json",Json.Str{libs ++ "/json/Json.bend"})]}
  input : Json.Json = Json.Obj{[("path",Json.Str{entry}),("source",Json.Str{source}),("syntax",Json.Str{syntax}),("root",Json.Str{root}),
    ("directory",Json.Str{dir}),("sqlModule",Json.Str{"./Sql.bend"}),("libs",Json.Str{libs}),("records",Json.Arr{records}),("aliases",aliases)]}
  do IO<Build>:
    Host.command("mkdir",["-p",dir])
    Session.copy_modules(["Sql.bend"],libs ++ "/sql",dir)
    Session.copy_modules(["Formats.bend"],libs ++ "/openapi",dir)
    reply : Json.Json <- Db.run("env",["DATABASE_URL=" ++ url,tool],[Json.Str{"stage"},input])
    check(reply,entry,root)

def compile(queries: P.Queries, project: Project, dir: String, +entry: String, +source: String) -> IO(Build):
  match queries:
    case P.Failure{at,msg}:
      do IO<Build>:
        return Rejected{Source.at(entry,source,at) ++ ": " ++ msg}
    case P.Queries{blocks}: stage(Module.masked(blocks,source,0n,[],[]),project,dir,entry,source)

def build(+project: Project, id: String, body: String) -> IO(Build):
  Project{+root, tmp, _} = project
  +dir = tmp ++ "/" ++ id
  +source = "import Base\nimport ./Sql.bend as Sql\nimport bend-web-framework@0.1.2.0/Json.bend as Json\n\n" ++ Probe.replace(body,"Sql.Pair(","Sql.BwfRowPair(")
  compile(P.source_scan(source,Lex.Cursor{source,0n},[]),project,dir,dir ++ "/Case.bend",source)

def diagnostic(xs: List<&2, Json.Json>, +output: String) -> Bool:
  match xs:
    case Nil{}: True{}
    case Json.Str{s} <> tail: String.contains(output,s) && diagnostic(tail,output)
    case _: False{}

def verify(built: Build, +c: Json.Json) -> Bool:
  match built:
    case Accepted{}: Lex.select(Bool,String.is_empty(name(c,"gap")),_ => String.is_empty(name(c,"reject")),_ => String.eq(name(c,"observed"),"accepted"))
    case Rejected{+log}:
      +wanted = Text.choose(String,String.is_empty(name(c,"gap")),name(c,"reject"),name(c,"observed"))
      Bool.not(String.is_empty(wanted) || String.eq(wanted,"accepted")) && String.contains(log,wanted) && diagnostic(Doc.items(Doc.get(c,"diagnostics")),log)

def message(built: Build) -> String:
  match built:
    case Accepted{}: "Unexpectedly accepted"
    case Rejected{log}: log
