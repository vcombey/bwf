import Base
import ../DevWatch/Snapshot.bend as Snapshot
import ../Tooling/Hash.bend as Hash
import ../Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json

def stamps(xs: List<&2, Snapshot.Stamp>) -> String:
  match xs:
    case Nil{}: ""
    case Snapshot.Stamp{path, identity} <> rest: Json.quote(path) ++ " " ++ identity ++ "\n" ++ stamps(rest)

def identities(+paths: List<&2, String>) -> IO(String):
  do IO<String>:
    +stats : List<&2, Snapshot.Stamp> <- Snapshot.read_paths(Hash.argv(paths))
    Lex.select(IO(String), Nat.is_eq(List.length(&2, String, paths), List.length(&2, Snapshot.Stamp, stats)),
      _ => do IO<String>: return stamps(List.sort(~Snapshot.Stamp, ~Snapshot.sorted, stats)), _ => IO.die(String, 1, "Input file changed"))

def absolute_paths(+root: String, names: List<&2, String>) -> List<&2, String>:
  match names:
    case Nil{}: []
    case name <> rest: (root ++ "/" ++ name) <> absolute_paths(root, rest)
