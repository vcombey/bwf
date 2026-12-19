import Base
import ./Commands.bend as C
import ../Tooling/Host.bend as Host
import ../Tooling/Process.bend as Child
import ../../libs/http/Text.bend as Text

def suite(target: String, argv: List<String>) -> IO(Unit):
  Child.run("env" <> ("BWF_TEST_TARGET=" ++ target) <> argv)

def native_suites(+root: String, names: List<&2, String>) -> IO(Unit):
  match names:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case name <> rest:
      do IO<Unit>:
        Child.run([root ++ "/tests/run-bend", name])
        native_suites(root, rest)

def required(missing: Bool) -> IO(Unit):
  match missing:
    case True{}: IO.die(Unit, 1, "DATABASE_URL required for database tests")
    case False{}:
      do IO<Unit>:
        return Unit{}

def database() -> IO(Unit):
  do IO<Unit>:
    address : String <- Host.environment("DATABASE_URL", "")
    required(String.is_empty(address))

def build_js(+root: String, +name: String, +artifact: String, run: Bool) -> IO(Unit):
  +file = root ++ "/build/" ++ artifact ++ ".js"
  do IO<Unit>:
    C.compile(root,"compile",root ++ "/tests/" ++ name ++ ".bend",file,"js",False{},False{})
    Text.choose(IO(Unit),run,Child.run(["bun",file]),do IO<Unit>: return Unit{})

def http(+root: String, target: String) -> IO(Unit):
  suite(target, [root ++ "/tests/http-smoke"])

def ihp(+root: String, target: String) -> IO(Unit):
  suite(target, [root ++ "/tests/run-bend","IhpSql"])

def journal(+root: String, target: String) -> IO(Unit):
  suite(target,[root ++ "/tests/journal-smoke"])

def journal_laws(root: String) -> IO(Unit):
  C.compile(root, "reference-check", "examples/canonical/PROOF.bend", "", "native", False{}, True{})

def auto_refresh(+root: String, +target: String) -> IO(Unit):
  +file = root ++ "/build/test-live-views" ++ Text.choose(String, String.eq(target, "js"), ".js", "")
  do IO<Unit>:
    C.compile(root, "compile", root ++ "/tests/LiveViews.bend", file, target, False{}, False{})
    Child.run(["bun", root ++ "/tests/auto_refresh.js", file])

def js(+root: String) -> IO(Unit):
  do IO<Unit>:
    Child.run([root ++ "/tests/run-bend", "I18n", "js"])
    journal_laws(root)
    suite("js", ["python3", root ++ "/tests/route_layouts.py"])
    Child.run([root ++ "/tests/run-bend","DevTypecheck"])
    database()
    build_js(root,"Security","security",True{})
    build_js(root,"Postgres","postgres",True{})
    build_js(root,"Visitor","visitor",True{})
    build_js(root,"ApplicationPool","application-pool",True{})
    build_js(root,"TypedSql","typedsql",True{})
    build_js(root,"TypedSqlAtomic","typedsql-atomic",True{})
    build_js(root,"TypedSqlTasks","typedsql-tasks",True{})
    build_js(root,"Server","server",False{})
    build_js(root,"JournalServer","test-journal",False{})
    ihp(root,"js")
    http(root,"js")
    journal(root,"js")
    auto_refresh(root,"js")

def direct(+root: String, +name: String) -> IO(Unit):
  Child.run(["bend",root ++ "/tests/" ++ name ++ ".bend","-o",root ++ "/build/" ++ String.to_lower(name)])

def native(+root: String) -> IO(Unit):
  +test = root ++ "/tests/"
  +out = root ++ "/build/"
  do IO<Unit>:
    Child.run([root ++ "/tests/run-bend", "I18n", "native"])
    journal_laws(root)
    Child.run(["bend",test ++ "Core.bend"])
    Child.run(["bend",test ++ "Layout.bend"])
    suite("native", ["python3", test ++ "route_layouts.py"])
    Child.run(["bend",test ++ "Json.bend"])
    C.compile(root,"interpret",test ++ "Html.bend","","native",False{},False{})
    Child.run([test ++ "run-bend","OpenApiTests","urls"])
    Child.run([test ++ "run-bend","OpenApiTests","handlers"])
    Child.run(["python3",test ++ "openapi_security.py"])
    Child.run(["python3",test ++ "typed_mcp.py"])
    Child.run([test ++ "run-bend","OpenApiFuzz"])
    Child.run([test ++ "run-bend","OpenApiTests","constraints"])
    native_suites(root,["NativeCache","FrameworkPackage"])
    Host.command("mkdir",["-p",out])
    direct(root,"Server")
    direct(root,"Postgres")
    direct(root,"Security")
    http(root,"native")
    database()
    Child.run(["python3",test ++ "session_identity.py"])
    Child.run(["python3",test ++ "shared_types.py"])
    Child.run(["python3",test ++ "column_domains.py"])
    Child.run(["python3",test ++ "response_formats.py"])
    native_suites(root,["TypedSqlChecks","SqlModels"])
    ihp(root,"native")
    C.compile(root,"compile",test ++ "Visitor.bend",out ++ "visitor","native",False{},False{})
    Child.run([out ++ "visitor"])
    C.compile(root,"compile",test ++ "ApplicationPool.bend",out ++ "application-pool","native",False{},False{})
    Child.run([out ++ "application-pool"])
    C.compile(root,"stock",test ++ "TypedSql.bend",out ++ "typedsql","native",False{},False{})
    C.compile(root,"stock",test ++ "TypedSqlTasks.bend",out ++ "typedsql-tasks","native",False{},False{})
    C.compile(root,"stock",test ++ "JournalServer.bend",out ++ "test-journal","native",False{},False{})
    Child.run([out ++ "postgres"])
    Child.run([out ++ "security"])
    Child.run([out ++ "typedsql"])
    C.compile(root,"stock",test ++ "TypedSqlAtomic.bend",out ++ "typedsql-atomic","native",False{},False{})
    Child.run([out ++ "typedsql-atomic"])
    Child.run([out ++ "typedsql-tasks"])
    journal(root,"native")
    auto_refresh(root,"native")
