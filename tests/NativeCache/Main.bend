import Base
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host

def app(mark: String) -> String:
  "import Base\n\ndef main() -> IO(Unit):\n  IO.print(" ++ String.quote(mark) ++ ")\n"

def build(+cli: String, entry: String, output: String, options: List<String>) -> IO(String):
  do IO<String>:
    result : U32 & (String & String) <- Probe.command(cli, "build" <> "--entry" <> entry <> "--output" <> output <> options, "")
    Host.process_result(result)

def failed(result: U32 & (String & String)) -> IO(Unit):
  (code, _) = result
  Probe.expect(U32.is_ne(code, 0), "The compiler accepted an invalid program")

def artifacts(+cli: String, +tmp: String) -> IO(Unit):
  +entry = tmp ++ "/main.bend"
  +output = tmp ++ "/app"
  do IO<Unit>:
    Host.write(entry, app("first"))
    _ : String <- build(cli, entry, output, [])
    one : String <- Host.run(output, [])
    +again : String <- build(cli, entry, output, [])
    Probe.expect(String.eq(one, "first\n") && String.contains(again, "Up to date:"), "Unchanged build was not reused: " ++ again)
    Host.write(entry, app("second"))
    _ : String <- build(cli, entry, output, [])
    +two : String <- Host.run(output, [])
    Probe.expect(String.eq(two, "second\n"), two)
    Host.write(output, "substituted")
    _ : String <- build(cli, entry, output, [])
    repaired : String <- Host.run(output, [])
    Probe.expect(String.eq(repaired, "second\n"), "Reused a replaced binary")
    before : String <- Host.run("ls", ["-di", output])
    fresh : String <- build(cli, entry, output, ["--fresh"])
    after : String <- Host.run("ls", ["-di", output])
    Probe.expect(Bool.not(String.contains(fresh, "Up to date:") || String.eq(before, after)), "--fresh reused a cached binary")
    Host.write(entry, "def main() -> Bogus: missing\n")
    result : U32 & (String & String) <- Probe.command(cli, ["build", "--entry", entry, "--output", output], "")
    failed(result)
    retained : String <- Host.run(output, [])
    Probe.expect(String.eq(retained, "second\n"), "Failed compilation replaced the previous binary")
    Host.write(entry, app("third"))
    _ : String <- build(cli, entry, output, [])
    last : String <- Host.run(output, [])
    Probe.expect(String.eq(last, "third\n"), "Build failed to recover")

def journal(+tool: String, +tmp: String) -> IO(Unit):
  +migrations = tmp ++ "/examples/canonical/Application/Migrations"
  +pg = tmp ++ "/postgres-toolchain"
  +entry = tmp ++ "/main.bend"
  +sql = migrations ++ "/001_init.sql"
  do IO<Unit>:
    Host.command("mkdir", ["-p", migrations, tmp ++ "/scripts", pg])
    Host.write(tmp ++ "/scripts/bwf", "test runner")
    Host.command("touch", [pg ++ "/postgres", pg ++ "/initdb", pg ++ "/pg_ctl"])
    Host.write(entry, "import Base\n")
    Host.write(sql, "create table a (id integer);")
    args : List<String> = ["journal", tmp, entry, pg, "test toolchain"]
    +one : String <- Host.run(tool, args)
    two : String <- Host.run(tool, ["journal", tmp, entry, pg, "test toolchain"])
    Probe.expect(Bool.not(String.is_empty(String.trim(one))) && String.eq(one, two), "Journal key is missing or unstable")
    Host.write(sql, "create table a (id text);")
    changed : String <- Host.run(tool, ["journal", tmp, entry, pg, "test toolchain"])
    Probe.expect(Bool.not(String.eq(one, changed)), "Journal reused a changed migration")
    Host.write(entry, "import ../../remote.bend as Remote\n")
    external : String <- Host.run(tool, ["journal", tmp, entry, pg, "test toolchain"])
    Probe.expect(String.is_empty(String.trim(external)), "Journal cached an external import")
    disabled : String <- Host.run("env", ["CC=bwf-test-clang", tool, "tools", ""])
    Probe.expect(String.is_empty(String.trim(disabled)), "External toolchain override was cached")

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> +root <> +scratch <> Nil{}:
      do IO<Unit>:
        artifacts(root ++ "/scripts/bwf", scratch)
        tool : String <- Host.run(root ++ "/scripts/bend-tool", ["NativeBuild", "--binary"])
        journal(String.trim(tool), scratch)
        IO.print("PASS native build reuse, source and migration invalidation, replaced outputs and failed builds")
    case _: IO.die(Unit, 1, "Expected project and scratch directories")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
