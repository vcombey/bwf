import Base
import ./App.bend as App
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
        "Api." ++ word, word)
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

def skeleton(+target_dir: String, +contract: String, +verb: String, +route: String, +raw_sig: String) -> String:
  +parts = split_arrows(raw_sig, "", [])
  +params = String.join(format_params(parts, 0n), ", ")
  +ret = qualify_type(unwrap_io(last_part(parts)))
  +api_rel = Paths.relative(target_dir, contract)
  +imports = "import Base\n" ++
    optional_import(raw_sig, "Controller.", "import Bwf.Controller as Controller") ++
    optional_import(raw_sig, "Contract.", "import Bwf.Contract as Contract") ++
    optional_import(raw_sig, "Form.", "import Bwf.Form as Form") ++
    optional_import(raw_sig, "Json.", "import Bwf.Json as Json") ++
    optional_import(raw_sig, "Text.", "import Bwf.Text as Text") ++
    "import " ++ api_rel ++ " as Api\n"
  imports ++ "\ndef action(" ++ params ++ ") -> IO(" ++ ret ++ "):\n" ++
    "  IO.die(" ++ ret ++ ", 1, \"TODO: implement " ++ verb ++ " " ++ route ++ "\")\n"

def create_missing(items: List<&2, App.Action>, +dir: String, +contract: String, +lines: List<&2, String>, +created: Nat) -> IO(Nat):
  match items:
    case Nil{}:
      do IO<Nat>:
        return created
    case App.Action{_, +name, +verb, +route, +file, _} <> rest:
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
            Host.write(full, skeleton(parent, contract, verb, route, raw_sig))
            IO.print("Created " ++ file)
            return Nat.add(created, 1n))
        create_missing(rest, dir, contract, lines, next)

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
        created : Nat <- create_missing(items, dir, contract, String.lines(code), 0n)
        found : List<&2, String> <- App.walk_dir(dir ++ "/routes", "routes")
        warn_orphans(found, App.expected_files(items), Paths.basename(contract))
        Lex.select(IO(Unit), Nat.is_eq(created, 0n), _ => IO.print("Routes are up to date."), _ => do IO<Unit>: return Unit{})
