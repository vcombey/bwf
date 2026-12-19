import Base
import ../Tooling/Host.bend as Host
import ../OpenApiCode/Embedded.bend as Embedded
import ../Tooling/Syntax.bend as Lex
import ./Paths.bend as Paths
import ./Responses.bend as Responses
import ./Session.bend as S
import ./Types.bend as Types
import ../Tooling/Document.bend as Doc
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def digits(s: String) -> Bool:
  match s:
    case SNil{}: True{}
    case SCon{c,tail}: Char.is_digit(c) && digits(tail)

def version(parts: List<&2,String>) -> Bool:
  match parts:
    case "3" <> minor <> +patch <> Nil{}: S.contains(["0","1","2"],minor) && Bool.not(String.is_empty(patch)) && digits(patch)
    case _: False{}

def string(value: Json.Json) -> Bool:
  match value:
    case Json.Str{_}: True{}
    case _: False{}

def declarations(xs: List<&2,Json.Json>, +col: Nat) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case row <> rest: Doc.text(S.at(row,col)) <> declarations(rest,col)

def default_error(rows: List<&2, Json.Json>, +code: String, fallback: String) -> String:
  match rows:
    case Nil{}: fallback
    case +row <> rest:
      Text.choose(String, String.eq(Doc.text(S.at(row, 3n)), code), Doc.text(S.at(row, 4n)), default_error(rest, code, fallback))

def action_helpers(+family: String, +reply: String, indexed: Bool, +rows: List<&2, Json.Json>) -> String:
  +failure = default_error(rows, "500", "")
  +missing = default_error(rows, "404", failure)
  +params = Text.choose(String, indexed, "-representation: Contract.Representation, -A: Data, ", "-A: Data, ")
  +typ = "Action.Task<" ++ reply ++ ", A>"
  +args = reply ++ ", A, query, "
  Text.choose(String, String.is_empty(failure), "",
    "\n\ndef attempt_" ++ family ++ "(" ++ params ++ "query: IO(Sql.Outcome(A))) -> " ++ typ ++ ":\n  Action.attempt(" ++ args ++ failure ++ ")" ++
    Text.choose(String, String.is_empty(missing), "",
      "\n\ndef require_" ++ family ++ "(" ++ params ++ "query: IO(Sql.Outcome(Maybe<&2, A>))) -> " ++ typ ++ ":\n  Action.require(" ++ args ++ missing ++ ", " ++ failure ++ ")"))

def families(xs: Doc.Fields) -> List<&2,Json.Json>:
  match xs:
    case (+key,Json.Arr{Json.Boolean{+html} <> +rows}) <> tail:
      +name = key ++ "Response"
      +negotiated = Responses.indexed(rows)
      index = Text.choose(String, negotiated, "<-representation: Contract.Representation> is " ++ Text.choose(String, Responses.negotiated(rows), "Type", "Data") ++ ":\n", " is Data:\n")
      +skip = key ++ "Unchanged"
      typ = "type " ++ name ++ index ++ String.join(declarations(rows,0n),"\n") ++ Text.choose(String, html, "\n  " ++ skip ++ "{}", "")
      media = Text.choose(String, negotiated, "representation: Contract.Representation, ", "")
      +reply = name ++ Text.choose(String, negotiated, "<representation>", "")
      +signature = media ++ "response: " ++ reply ++ ") -> IO(Controller.Response):\n"
      +args = Text.choose(String,negotiated,"representation, response","response")
      fn = Text.choose(String, html, "def render_requested_" ++ name ++ "(partial: Bool, ", "def render_" ++ name ++ "(") ++ signature ++
        "  match response:\n" ++ String.join(declarations(rows,1n),"\n") ++
        Text.choose(String, html, "\n    case " ++ skip ++ "{}: do IO<Controller.Response>: return Controller.unchanged()" ++
          "\n\ndef render_" ++ name ++ "(" ++ signature ++ "  render_requested_" ++ name ++ "(False{}, " ++ args ++ ")", "")
      Json.Str{typ} <> Json.Str{fn ++ action_helpers(key, reply, negotiated, rows)} <> families(tail)
    case _: []

def redirects(xs: List<&2,Json.Json>) -> Bool:
  match xs:
    case Nil{}: False{}
    case Json.Str{source} <> rest: String.contains(source,"Contract.redirect(") || redirects(rest)
    case _ <> rest: redirects(rest)

def all(name: String) -> S.Job<List<&2,Json.Json>>:
  do S.Job<List<&2,Json.Json>>:
    obj : Json.Json <- S.table(name)
    return S.values(S.fields(obj))

def schema_ref(name: String) -> String:
  token = String.join(String.split(String.join(String.split(name,'~'),"~0"),'/'),"~1")
  "#/components/schemas/" ++ Text.encode(token)

def models(items: List<&2, String>, +excluded: List<&2,String>) -> S.Job<Unit>:
  match items:
    case Nil{}: S.Job.pure(Unit, Unit{})
    case +name <> +rest:
      Lex.select(S.Job<Unit>,S.contains(excluded,name),_ => models(rest,excluded),_ =>
        do S.Job<Unit>:
          model : Json.Json <- Types.node(Json.Obj{[("$ref", Json.Str{schema_ref(name)})]}, name, [])
          Types.include_reader(Doc.text(S.at(model,0n)))
          models(rest,excluded))

# Operations already chose the right codecs for their parameters, forms
# and responses. PostgreSQL columns always need their database codecs.
def export_models(schemas: Json.Json) -> S.Job<Unit>:
  do S.Job<Unit>:
    used : Json.Json <- S.table("resolvedSchemas")
    shared : Json.Json <- S.table("sharedNames")
    +columns : List<&2,String> = S.keys(S.fields(shared))
    excluded : List<&2,String> = List.append(&2,String,S.keys(S.fields(used)),columns)
    models(S.keys(S.fields(schemas)),excluded)
    models(columns,[])

# Keep the typed declarations byte-stable when only document metadata changes.
def metadata(document: String, +info: Json.Json) -> Json.Json:
  Json.Str{"import Base\n\n" ++ Embedded.function(document) ++
    "\n\ndef title() -> String:\n  " ++ String.quote(S.string(info,"title")) ++
    "\n\ndef version() -> String:\n  " ++ String.quote(S.string(info,"version")) ++ "\n"}

# Embed exactly the predicates used to check schema witnesses. This also
# works for consumers pinned to a package predating format assertions.
def predicates(root: String) -> S.Job<List<&2, Json.Json>>:
  S.Job{state =>
    do IO<S.State & S.ResultOf(List<&2, Json.Json>)>:
      code : String <- Host.read(root ++ "/libs/openapi/Formats.bend")
      lines : List<&2, String> = List.filter(~String, ~(line => Bool.not(String.starts_with(line, "import "))), String.lines(code))
      return (state, Done{[Json.Str{String.join(lines, "\n")}]})}

def source(+modules: Json.Json, +document: String, +info: Json.Json) -> S.Job<Json.Json>:
  do S.Job<Json.Json>:
    enums : Json.Json <- S.table("enums")
    +models_code : Json.Json <- S.table("modelsSource")
    +definitions : List<&2,Json.Json> <- all("definitions")
    root : Json.Json <- S.table("root")
    helpers : List<&2,Json.Json> <- Lex.select(S.Job<List<&2,Json.Json>>,
      List.any(~&2, ~Json.Json, ~(v => String.contains(Doc.text(v), "bwf_format(")), definitions),
      _ => predicates(Doc.text(root)), _ => S.Job.pure(List<&2,Json.Json>, []))
    defs : List<&2,Json.Json> = Text.choose(List<&2,Json.Json>,Doc.exists(models_code),List.append(&2,Json.Json,definitions,[models_code]),definitions)
    bodies : List<&2,Json.Json> <- all("bodies")
    ops : List<&2,Json.Json> <- all("operations")
    writers : List<&2,Json.Json> <- all("writers")
    readers : List<&2,Json.Json> <- all("readers")
    proofs : List<&2,Json.Json> <- all("replyDefinitions")
    fs : Json.Json <- S.table("families")
    +replies : List<&2,Json.Json> = families(S.fields(fs))
    chunks : List<&2,Json.Json> = List.append(&2,Json.Json,writers,List.append(&2,Json.Json,readers,List.append(&2,Json.Json,proofs,replies)))
    tools : Json.Json <- S.table("mcp")
    imports : Doc.Fields = Text.choose(Doc.Fields, Doc.exists(tools), S.fields(modules), Doc.without(S.fields(modules), "Mcp"))
    flag : Json.Json <- S.table("splitDocument")
    +split : Bool = Doc.truth(flag)
    +code : Json.Json <- S.emit(Text.choose(String,split,"dev_module","module"),[Json.Arr{S.entries(imports)},Json.Str{Text.choose(String,split,"",document)},Json.Arr{S.entries(S.fields(enums))},
      Json.Arr{List.append(&2,Json.Json,helpers,defs)},Json.Arr{bodies},Json.Arr{ops},Json.Arr{chunks},Json.Boolean{redirects(replies)},Doc.get(info,"title"),Doc.get(info,"version")])
    forms : Json.Json <- S.table("forms")
    output : Json.Json = Lex.select(Json.Json,split,_ => Json.Arr{[code,metadata(document,info)]},_ => code)
    return Json.Arr{[output,Json.Obj{S.fields(forms)}]}

def compile(+doc: Json.Json, imports: Json.Json, document: String) -> S.Job<Json.Json>:
  +info = Doc.get(doc,"info")
  +paths = Doc.get(doc,"paths")
  do S.Job<Json.Json>:
    S.require(version(String.split(S.string(doc,"openapi"),'.')),"Expected OpenAPI 3.0.x, 3.1.x or 3.2.x")
    S.require(string(Doc.get(info,"title")) && string(Doc.get(info,"version")),"Expected info.title and info.version strings")
    S.require(Bool.not(Paths.present(Doc.get(doc,"webhooks"))),"Unsupported webhooks")
    S.require(Types.object(paths),"Expected OpenAPI paths")
    S.put("form-document",doc)
    Paths.paths(S.fields(paths),[],String.starts_with(S.string(doc,"openapi"),"3.2."))
    export_models(Doc.get(Doc.get(doc,"components"),"schemas"))
    source(imports,document,info)
