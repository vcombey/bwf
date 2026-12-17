import Base
import ../Probe.bend as Probe
import ../Metadata.bend as Metadata
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Host.bend as Host
import ../../libs/json/Json.bend as Json

def contains_all(+source: String, items: List<&2, String>) -> Bool:
  match items:
    case Nil{}: True{}
    case x <> rest: String.contains(source, x) && contains_all(source, rest)

def keys(fields: List<&2, Sigma<&2, &2, String, _ => Json.Json>>) -> List<&2, String>:
  match fields:
    case Nil{}: []
    case (name, _) <> rest: name <> keys(rest)

def verify(output: Json.Json, evolved: Bool) -> IO(Unit):
  match output:
    case Json.Arr{Json.Str{+source} <> Json.Obj{+fields} <> Nil{}}:
      +names = String.join(List.sort(~String, ~String.is_le, keys(fields)), " ")
      +columns = Doc.strings(Doc.items(Doc.get(Json.Obj{fields}, "AuditPerson")))
      +article = Doc.strings(Doc.items(Doc.get(Json.Obj{fields}, "Article")))
      do IO<Unit>:
        Probe.expect(String.eq(names, "Article ArticleComment ArticleFavorite AuditEvent AuditEventsRecent AuditPerson BwfSession Follow User"), names)
        Probe.expect(String.eq(String.join(columns, ","), "id,article_id,state,payload,display name,parent"), "Incorrect audit.people fields")
        Probe.expect(contains_all(source, ["AuditEvent{id: Sql.Integer}", "id: Sql.Id<\"audit.people\">", "article_id: Maybe<&2, Sql.Id<\"articles\">>",
          "parent: Maybe<&2, Sql.Id<\"audit.people\">>", "state: Sql.Enum<\"audit.state\">", "payload: Maybe<&2, Json.Json>"]), "Incorrect catalog types")
        Probe.expect(Bool.not(evolved) || (String.ends_with(String.join(article, ","), ",teaser") &&
          String.contains(source, "teaser: Maybe<&2, String>")), "Additive migration missing from the regenerated model")
    case _: IO.die(Unit, 1, "Invalid model catalog")

def catalog(tool: String) -> IO(Json.Json):
  do IO<Json.Json>:
    reply : Json.Json <- Metadata.run(tool, [], [Json.Str{"models"}])
    return Doc.get(reply, "ok")

def execute(tool: String, sql: String) -> IO(Unit):
  do IO<Unit>:
    +reply : Json.Json <- Metadata.run(tool, [], [Json.Str{"exec"}, Json.Str{sql}])
    Probe.expect(Maybe.is_some(&2, Json.Json, Json.field(reply, "ok")), Doc.text(Doc.get(reply, "error")))

def collision(tool: String) -> IO(Unit):
  do IO<Unit>:
    reply : Json.Json <- Metadata.run(tool, [], [Json.Str{"models"}])
    +message : String = Doc.text(Doc.get(reply, "error"))
    Probe.expect(contains_all(message, ["model name collision", "articles"]), message)

def rejected(result: U32 & (String & String)) -> IO(Unit):
  (code, (out, err)) = result
  +message = out ++ err
  Probe.expect(U32.is_ne(code, 0) && contains_all(message, ["Db.Article", "missing columns:", "teaser"]), message)

def expect_diagnostic(result: U32 & (String & String), +expected: String) -> IO(Unit):
  (code, (out, err)) = result
  +message = out ++ err
  Probe.expect(U32.is_ne(code, 0) && String.contains(message, expected), "Expected " ++ expected ++ "\n" ++ message)

def watch_rejected(+cli: String, +entry: String, source: String, expected: String) -> IO(Unit):
  do IO<Unit>:
    Host.write(entry, source)
    result : U32 & (String & String) <- Probe.command(cli, ["check", "--entry", entry], "")
    expect_diagnostic(result, expected)

def check_watch(+cli: String, +entry: String, +source: String) -> IO(Unit):
  do IO<Unit>:
    Host.write(entry, source)
    Host.command(cli, ["test", "--entry", entry])
    watch_rejected(cli, entry, Probe.replace(source, "Db.change.AuditPerson{_}", "Db.change.User{_}"), "constructor of")
    watch_rejected(cli, entry, Probe.replace(source, "    case Inr{Db.change.AuditPerson{_}}: False{}\n", ""), "doesn't cover Inr")
    watch_rejected(cli, entry, Probe.replace(source, "Db.watch(tables(),", "Db.watch([Db.table.Article{}],"), "expected")
    watch_rejected(cli, entry, Probe.replace(source, "Db.table.AuditEvent{}, Db.table.AuditEventsRecent{}", "Db.table.AuditEventsRecent{}, Db.table.AuditEvent{}"), "expected")
    watch_rejected(cli, entry, Probe.replace(source, "Db.table.AuditEvent{}, Db.table.AuditEventsRecent{}", "Db.table.AuditEvent{}"), "expected")

def check(+root: String, +scratch: String) -> IO(Unit):
  +fixture = root ++ "/tests/SqlModels"
  +migrations = scratch ++ "/examples/canonical/Migrations"
  +cli = scratch ++ "/scripts/bwf"
  +entry = scratch ++ "/main.bend"
  +binary = scratch ++ "/article"
  do IO<Unit>:
    Host.command("mkdir", ["-p", migrations, scratch ++ "/.bwf"])
    Host.write(entry, "import Base\n")
    Host.command("cp", ["-R", root ++ "/scripts", root ++ "/src", root ++ "/libs", scratch])
    Host.command("ln", ["-s", root ++ "/node_modules", scratch ++ "/node_modules"])
    Host.command("ln", ["-s", root ++ "/.bwf/tools", scratch ++ "/.bwf/tools"])
    Host.command("ln", ["-s", root ++ "/.bwf/toolchains", scratch ++ "/.bwf/toolchains"])
    Host.command("cp", ["-R", root ++ "/examples/canonical/Migrations/.", migrations])
    +schema : String <- Host.read(fixture ++ "/schema.sql")
    Host.write(migrations ++ "/900_audit.sql", schema)
    tool_path : String <- Host.run(root ++ "/scripts/bend-tool", ["SqlMetadata", "--binary"])
    +tool : String = String.trim(tool_path)
    execute(tool, schema)
    initial : Json.Json <- catalog(tool)
    verify(initial, False{})
    +view : String = scratch ++ "/Reader.bend"
    Host.command("cp", [fixture ++ "/Reader.bend", view])
    Host.command(cli, ["check", "--entry", view])
    watch : String <- Host.read(fixture ++ "/Watch.bend.in")
    check_watch(cli, entry, watch)
    body : String <- Host.read(fixture ++ "/Article.bend.in")
    +source : String = "import Base\nimport bend-web-framework@0.1.2.0/Sql.bend as Sql\n" ++ body
    Host.write(entry, source)
    Host.command(cli, ["build", "--entry", entry, "--output", binary])
    +seed : String <- Host.read(fixture ++ "/seed.sql")
    execute(tool, seed)
    +output : String <- Host.run(binary, [])
    Probe.expect(String.eq(output, "typed model\nupdated model\n"), output)
    evolved : Json.Json <- catalog(tool)
    verify(evolved, True{})
    Host.write(migrations ++ "/901_teaser.sql", seed)
    Host.command(cli, ["check", "--entry", entry])
    Host.write(entry, Probe.replace(source, "SELECT a.*", "SELECT a.id"))
    error : U32 & (String & String) <- Probe.command(cli, ["check", "--entry", entry], "")
    rejected(error)
    execute(tool, "create table article (id text)")
    collision(tool)
    IO.print("PASS generated table models, view imports, typed stars, schema evolution and diagnostics")

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> root <> scratch <> Nil{}: check(root, scratch)
    case _: IO.die(Unit, 1, "Expected project and scratch directories")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
