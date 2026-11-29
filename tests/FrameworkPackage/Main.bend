import Base
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def installed(tool: String, +project: String, store: String, dialect: String, module: String) -> IO(String):
  do IO<String>:
    doc : String <- Host.run(tool, ["package", project, store, dialect])
    parsed : Json.Json <- Probe.parse(Json.parse(doc))
    Probe.string(Json.field(parsed, module))

def prefix(parts: String & String) -> String:
  (first, _) = parts
  first

def check(+root: String, +tmp: String, +tool: String) -> IO(Unit):
  +project = tmp ++ "/project"
  +store = tmp ++ "/lib"
  +entry = tmp ++ "/main.bend"
  +module : String = "src/Bwf/Server.bend"
  +source = project ++ "/" ++ module
  +local : String = "import ./libs/sql/BwfGeneratedModels.bend as Db\n"
  do IO<Unit>:
    Host.command("mkdir", ["-p", project ++ "/src"])
    Host.command("cp", ["-R", root ++ "/libs", project ++ "/libs"])
    Host.command("cp", ["-R", root ++ "/src/Bwf", project ++ "/src/Bwf"])
    +address : String <- installed(tool, project, store, "modern", module)
    +key : String = prefix(Text.split_first(address, '/'))
    +folder : String = store ++ "/" ++ key
    checked : String <- Host.run("sh", ["-ec", "cd \"$1\"; test -f src/Bwf/effs/crypto.c && test -f src/Bwf/effs/crypto.js; sed 's/ /  /' manifest > ../checked; if command -v sha256sum >/dev/null; then sha256sum -c --status ../checked; sha256sum manifest; else shasum -a 256 -c -s ../checked; shasum -a 256 manifest; fi", "verify", folder])
    Probe.expect(String.eq(key, "0x" ++ String.take(checked, 32n)), "Incorrect package hash")
    stamp : String <- Host.run("ls", ["-di", folder])
    again : String <- installed(tool, project, store, "modern", module)
    stamp2 : String <- Host.run("ls", ["-di", folder])
    Probe.expect(String.eq(address, again) && String.eq(stamp, stamp2), "Installing an existing revision replaced it")
    content : String <- Host.read(source)
    Host.write(source, content ++ "\n# Changed framework source\n")
    new : String <- installed(tool, project, store, "modern", module)
    Probe.expect(Bool.not(String.eq(address, new)), "Changed framework retained the same address")
    Host.command("mkdir", [tmp ++ "/app"])
    Host.write(tmp ++ "/app/Main.bend", "import ./src/Bwf/Server.bend as S\n" ++ local)
    Host.write(tmp ++ "/links.json", "{" ++ Json.quote(tmp ++ "/app/" ++ module) ++ ":" ++ Json.quote(address) ++ "}")
    Host.command(tool, ["link", tmp ++ "/app", tmp ++ "/links.json"])
    linked : String <- Host.read(tmp ++ "/app/Main.bend")
    Probe.expect(String.eq(linked, "import " ++ address ++ " as S\n" ++ local), "Staged imports differ")
    +html : String <- installed(tool, project, store, "legacy", "libs/html/Html.bend")
    Probe.expect(Bool.not(String.eq(prefix(Text.split_first(html, '/')), key)), "Dialect did not change the package address")
    Host.write(entry, "import Base\nimport " ++ html ++ " as Html\ndef main() -> IO(Unit):\n  IO.print(Html.escape(\"<Bwf>\"))\n")
    actual : String <- Host.run("env", ["BEND_LIB=" ++ store, "BEND_HUB=http://127.0.0.1:1", "bend", entry])
    Probe.expect(String.eq(String.trim(actual), "&lt;Bwf&gt;"), "Offline consumer returned unexpected HTML")
    IO.print("PASS Bend package manifest, immutable revisions, application imports and offline consumer")

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> +root <> scratch <> Nil{}:
      do IO<Unit>:
        path : String <- Host.run(root ++ "/scripts/bend-tool", ["Dialect", "--binary"])
        check(root, scratch, String.trim(path))
    case _: IO.die(Unit, 1, "Expected project and scratch directories")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
