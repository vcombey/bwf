import Base
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

type Stamp is Data:
  Stamp{path: String, identity: String}

def read_paths(paths: List<String>) -> IO(List<&2, Stamp>):
  import "./snapshot.c"

def sorted(left: Stamp, right: Stamp) -> Bool:
  match left right:
    case Stamp{path, _} Stamp{other, _}: String.is_le(path, other)

def read(+root: String, entry: String) -> IO(List<&2, Stamp>):
  do IO<List<&2, Stamp>>:
    files : List<&2, Stamp> <- read_paths([entry, root ++ "/Application", root ++ "/Web", root ++ "/examples/canonical", root ++ "/libs",
      root ++ "/src", root ++ "/tailwind", root ++ "/scripts/bun"])
    return List.sort(~Stamp, ~sorted, files)

def paths(stamps: List<&2, Stamp>) -> List<&2, String>:
  match stamps:
    case Nil{}: []
    case Stamp{path, _} <> rest: path <> paths(rest)

@unsafe
def changes(+previous: List<&2, Stamp>, +current: List<&2, Stamp>) -> List<&2, String>:
  match previous current:
    case Nil{} _: paths(current)
    case _ Nil{}: paths(previous)
    case Stamp{+old_path, old} <> older Stamp{+new_path, new} <> newer:
      Lex.select(List<&2, String>, String.is_lt(old_path, new_path),
        _ => old_path <> changes(older, current),
        _ => Lex.select(List<&2, String>, String.is_gt(old_path, new_path),
          _ => new_path <> changes(previous, newer),
          _ =>
            +tail = changes(older, newer)
            Text.choose(List<&2, String>, String.eq(old, new), tail, new_path <> tail)))
