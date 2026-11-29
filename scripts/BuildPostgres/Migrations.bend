import Base
import ../Tooling/Host.bend as Host
import ../Tooling/SourceText.bend as SourceText
import ../../libs/http/Text.bend as Text

def Snapshot() -> Data:
  List<&2, Text.Field>

def sql(name: String) -> Bool:
  String.ends_with(name, ".sql")

def read_files(names: List<&2, String>, +directory: String) -> IO(Snapshot):
  match names:
    case Nil{}:
      do IO<Snapshot>:
        return []
    case +name <> rest:
      do IO<Snapshot>:
        text : String <- SourceText.read(directory ++ "/" ++ name, "Invalid UTF-8 in migration file")
        files : Snapshot <- read_files(rest, directory)
        return Text.Field{name, text} <> files

def snapshot(+directory: String) -> IO(Snapshot):
  do IO<Snapshot>:
    names : List<&2, String> <- Host.directory_names(directory)
    read_files(List.sort(~String, ~String.is_le, List.filter(~String, ~sql, names)), directory)

def equal(left: Snapshot, right: Snapshot) -> Bool:
  match left right:
    case Nil{} Nil{}: True{}
    case Text.Field{key, value} <> xs Text.Field{other, source} <> ys:
      String.eq(key, other) && String.eq(value, source) && equal(xs, ys)
    case _ _: False{}

def write(files: Snapshot, +directory: String) -> IO(Unit):
  match files:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case Text.Field{name, text} <> rest:
      do IO<Unit>:
        Host.write(directory ++ "/" ++ name, text)
        write(rest, directory)
