import Base
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../Tooling/Document.bend as Doc
import ../../libs/json/Json.bend as Json

def named(xs: List<&2,String>) -> Doc.Fields:
  match xs:
    case Nil{}: []
    case +alias <> rest: (alias,Json.Str{"bend-web-framework@0.1.2.0/" ++ alias ++ ".bend"}) <> named(rest)

def libraries() -> Doc.Fields:
  named(["Text","Url","Route","Contract","Controller","Router","Mcp","Form","Action","ErrorPage","Sql","Http","Accept","Html","Json"])

def find_contract(+dir: String, candidates: List<&2, String>) -> IO(String):
  match candidates:
    case Nil{}: IO.die(String, 1, "Project " ++ dir ++ " requires openapi.yaml, openapi.yml, or openapi.json")
    case name <> rest:
      +file = dir ++ "/" ++ name
      do IO<String>:
        found : Bool <- Host.is_file(file)
        Lex.select(IO(String), found, _ => do IO<String>: return file, _ => find_contract(dir, rest))

def contract(dir: String) -> IO(String):
  find_contract(dir, ["openapi.yaml", "openapi.yml", "openapi.json"])

def input(+path: String) -> IO(String):
  Lex.select(IO(String), String.ends_with(path,"/Gen.bend"), _ => contract(Host.parent(path)), _ =>
    Lex.select(IO(String), String.ends_with(path,"/Gen/Api.bend"),
    _ => contract(Host.parent(Host.parent(path))), _ => do IO<String>: return path))
