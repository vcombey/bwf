import Base
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

type Stamp is Data:
  Stamp{path: String, identity: String}

def read_paths(paths: List<String>) -> IO(List<&2, Stamp>):
  import "./snapshot.c"

def sorted(left: Stamp, right: Stamp) -> Bool:
  match left right:
    case Stamp{path, _} Stamp{other, _}: String.is_le(path, other)

def root_sources(names: List<&2, String>, +root: String, +entry: String) -> List<String>:
  match names:
    case Nil{}: []
    case +name <> +rest:
      +path = root ++ "/" ++ name
      source = String.ends_with(name, ".bend") || String.ends_with(name, ".yaml") ||
        String.ends_with(name, ".yml") || String.ends_with(name, ".json")
      Lex.select(List<String>, source && Bool.not(String.eq(path, entry) || String.eq(name,"Gen.bend")),
        _ => path <> root_sources(rest, root, entry), _ => root_sources(rest, root, entry))

def read(+root: String, +entry: String) -> IO(List<&2, Stamp>):
  do IO<List<&2, Stamp>>:
    names : List<&2, String> <- Host.directory_names(root)
    files : List<&2, Stamp> <- read_paths(List.append(&1, String,
      [entry, root ++ "/routes", root ++ "/components", root ++ "/Controller", root ++ "/View", root ++ "/Model", root ++ "/Migrations",
       root ++ "/Application", root ++ "/Web", root ++ "/examples/canonical", root ++ "/libs",
       root ++ "/src", root ++ "/tailwind", root ++ "/scripts/bun", root ++ "/scripts/I18n",
       root ++ "/locales"], root_sources(names, root, entry)))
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
