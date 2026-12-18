import Base
import ./App.bend as App
import ./Controller.bend as Controller
import ../Tooling/Document.bend as Doc
import ../Tooling/Host.bend as Host
import ../Tooling/Paths.bend as Paths
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

def builtin_type(name: String) -> Bool:
  List.contains(~String, ~String.eq,
    ["IO", "Bool", "String", "Nat", "U32", "Int", "F64", "Char", "Unit", "List", "Maybe", "Result", "Sigma", "Type", "Data"],
    name)

def qualify_word(+word: String) -> String:
  match word:
    case SCon{+c, _}:
      Text.choose(String, Char.is_upper(c) && Bool.not(String.contains(word, ".")) && Bool.not(builtin_type(word)),
        "Gen." ++ word, word)
    case SNil{}: ""

def type_char(+c: Char) -> Bool:
  Char.is_alpha(c) || Char.is_digit(c) || Char.is_eq(c, '_') || Char.is_eq(c, '.')

def scan_word(text: String, +rev: String) -> String & String:
  match text:
    case SCon{+c, +rest}:
      Lex.select(String & String, type_char(c),
        _ => scan_word(rest, SCon{c, rev}),
        _ => (String.reverse(rev), SCon{c, rest}))
    case SNil{}: (String.reverse(rev), "")

def qualify_scanned(parts: String & String, next: String -> String) -> String:
  (word, tail) = parts
  qualify_word(word) ++ next(tail)

@unsafe
def qualify_type(text: String) -> String:
  match text:
    case SNil{}: ""
    case SCon{+c, +rest}:
      Lex.select(String, Char.is_alpha(c), _ =>
        qualify_scanned(scan_word(SCon{c, rest}, ""), tail => qualify_type(tail)),
        _ => Char.show(c) ++ qualify_type(rest))

@unsafe
def split_arrows(+text: String, +current: String, +acc: List<&2, String>) -> List<&2, String>:
  match text:
    case SNil{}: List.reverse(&2, String, String.trim(current) <> acc)
    case SCon{+c, +rest}:
      Lex.select(List<&2, String>, String.starts_with(SCon{c, rest}, " -> "),
        _ => split_arrows(String.drop(SCon{c, rest}, 4n), "", String.trim(current) <> acc),
        _ => split_arrows(rest, current ++ Char.show(c), acc))

def named_binder(parts: String & String) -> String:
  (binder, typ) = parts
  binder ++ ": " ++ qualify_type(typ)

def named_param(+raw: String, +index: Nat) -> String:
  Lex.select(String, String.starts_with(raw, "@"), _ =>
    named_binder(Text.split_first(String.drop(raw, 1n), ':')), _ =>
    +q = qualify_type(raw)
    +label = Text.choose(String, Nat.is_eq(index, 0n), "context",
      Text.choose(String, String.eq(q, "Bool"), "fragment", "p" ++ Nat.show(index)))
    label ++ ": " ++ q)

def format_params(parts: List<&2, String>, +index: Nat) -> List<&2, String>:
  match parts:
    case Nil{}: []
    case _ <> Nil{}: []
    case head <> rest: named_param(head, index) <> format_params(rest, Nat.add(index, 1n))

def last_part(parts: List<&2, String>) -> String:
  match parts:
    case Nil{}: "IO(Unit)"
    case x <> Nil{}: x
    case _ <> rest: last_part(rest)

def unwrap_io(+ret: String) -> String:
  Text.choose(String, String.starts_with(ret, "IO(") && String.ends_with(ret, ")"),
    String.take(String.drop(ret, 3n), Nat.sub(String.length(ret), 4n)), ret)

def find_signature(lines: List<&2, String>, +prefix: String) -> String:
  match lines:
    case Nil{}: ""
    case +line <> rest:
      Lex.select(String, String.starts_with(line, prefix),
        _ => String.trim(String.drop(line, String.length(prefix))),
        _ => find_signature(rest, prefix))

def optional_import(+sig: String, +needle: String, line: String) -> String:
  Text.choose(String, String.contains(sig, needle), line ++ "\n", "")

def skeleton(api: String, +verb: String, +route: String, +raw_sig: String) -> String:
  +parts = split_arrows(raw_sig, "", [])
  +params = String.join(format_params(parts, 0n), ", ")
  +ret = qualify_type(unwrap_io(last_part(parts)))
  +imports = "import Base\nimport " ++ api ++ " as Gen\n\n" ++
    optional_import(raw_sig, "Controller.", "import bend-web-framework@0.1.2.0/Controller.bend as Controller") ++
    optional_import(raw_sig, "Contract.", "import bend-web-framework@0.1.2.0/Contract.bend as Contract") ++
    optional_import(raw_sig, "Form.", "import bend-web-framework@0.1.2.0/Form.bend as Form") ++
    optional_import(raw_sig, "Json.", "import bend-web-framework@0.1.2.0/Json.bend as Json") ++
    optional_import(raw_sig, "Text.", "import bend-web-framework@0.1.2.0/Text.bend as Text")
  imports ++ "\ndef action(" ++ params ++ ") -> IO(" ++ ret ++ "):\n" ++
    "  IO.die(" ++ ret ++ ", 1, \"TODO: implement " ++ verb ++ " " ++ route ++ "\")\n"

def form_source(types: List<&2,String>, +name: String, api: String, +parameters: String, +standalone: Bool) -> String:
  match types:
    case context <> _ <> _ <> _ <> body <> reply <> Nil{}:
      +ctx = String.trim(context)
      +model = qualify_type(String.trim(body))
      +response = qualify_type(String.trim(reply))
      "import Base\nimport " ++ api ++ " as Gen\n\nimport bend-web-framework@0.1.2.0/Controller.bend as Controller\n" ++ Text.choose(String,standalone,"import bend-web-framework@0.1.2.0/Html.bend as Html\n","") ++
        optional_import(ctx ++ parameters,"Contract.","import bend-web-framework@0.1.2.0/Contract.bend as Contract") ++ "\n" ++
        Text.choose(String,standalone,"def form_html(form: Gen." ++ name ++ "View<Gen.no_" ++ name ++ "_errors>) -> Html.Html:\n  Html.Fragment{[]}\n\n","") ++
        "def action(context: " ++ ctx ++ ", " ++ parameters ++ "input: " ++ model ++ ") -> IO(" ++ response ++ "):\n" ++
        "  IO.die(" ++ response ++ ", 1, \"TODO: implement " ++ name ++ "\")\n"
    case _: ""

def form_arguments(parts: String & String) -> List<&2,String>:
  (_,+inside) = parts
  String.split(String.take(inside,Nat.sub(String.length(inside),1n)),',')

def form_starter(parts: List<&2,String>, +name: String, api: String, +parameters: String, +index: Nat, standalone: Bool) -> String:
  match parts:
    # The last two arguments select the renderer and stay internal to BWF.
    case "@format:Contract.Representation" <> "Bool" <> signature <> Nil{}:
      form_source(form_arguments(Text.split_first(signature,'<')),name,api,"format: Contract.Representation, " ++ parameters,standalone)
    case "Contract.Representation" <> "Bool" <> signature <> Nil{}:
      form_source(form_arguments(Text.split_first(signature,'<')),name,api,parameters,standalone)
    case part <> rest: form_starter(rest,name,api,parameters ++ named_param(part,index) ++ ", ",Nat.add(index,1n),standalone)
    case _: ""

def create_missing(items: List<&2, App.Action>, +dir: String, +lines: List<&2, String>, +created: Nat, +pages: List<&2,Controller.Page>) -> IO(Nat):
  match items:
    case Nil{}:
      do IO<Nat>:
        return created
    case App.Action{_, +name, +verb, +route, +file, _, live, content, _, _} <> rest:
      +full = dir ++ "/" ++ file
      do IO<Nat>:
        exists : Bool <- Host.is_file(full)
        next : Nat <- Lex.select(IO(Nat), exists, _ =>
          do IO<Nat>:
            return created, _ =>
          do IO<Nat>:
            +raw_sig : String = find_signature(lines, "    case On" ++ name ++ "{}: ")
            +parent : String = Host.parent(full)
            Host.command("mkdir", ["-p", "--", parent])
            +api : String = Paths.relative(parent,dir ++ "/Gen/Types.bend")
            standalone : Bool = Doc.exists(Doc.get(content,"text/html")) && List.is_empty(&2,Controller.Page,Controller.injected(pages,name)) && List.is_empty(&2,Text.Field,Controller.page_views(pages,name,route))
            starter : String = Text.choose(String,live,
              form_starter(split_arrows(raw_sig,"",[]),name,api,"",1n,standalone),
              skeleton(api, verb, route, raw_sig))
            Host.write(full, starter)
            IO.print("Created " ++ file)
            return Nat.add(created, 1n))
        create_missing(rest, dir, lines, next, pages)

def warn_orphans(found: List<&2, String>, +expected: List<&2, String>, +contract: String) -> IO(Unit):
  match found:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case +file <> rest:
      do IO<Unit>:
        Lex.select(IO(Unit), List.contains(~String, ~String.eq, expected, file),
          _ => do IO<Unit>: return Unit{},
          _ => IO.print("Warning: orphan route file " ++ file ++ " (not declared in " ++ contract ++ ")"))
        warn_orphans(rest, expected, contract)

def run(+contract: String, +code: String, result: Result<&2, &2, String, List<&2, App.Action>>) -> IO(Unit):
  match result:
    case Fail{error}: IO.die(Unit, 1, contract ++ ": " ++ error)
    case Done{+items}:
      +dir = Host.parent(contract)
      do IO<Unit>:
        views : List<&2,Controller.Page> <- App.pages(items,dir)
        created : Nat <- create_missing(items, dir, String.lines(code), 0n, views)
        found : List<&2, String> <- App.walk_dir(dir ++ "/routes", "routes")
        warn_orphans(App.verbs(found), App.expected_files(items), Paths.basename(contract))
        Lex.select(IO(Unit), Nat.is_eq(created, 0n), _ => IO.print("Routes are up to date."), _ => do IO<Unit>: return Unit{})
