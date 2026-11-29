import Base
import ../Tooling/Hash.bend as Hash
import ./Source.bend as Source
import ../Tooling/Host.bend as Host
import ../Tooling/JsonIO.bend as JsonIO
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def rename(from: String, to: String) -> IO(U32):
  import "./rename.c"

def names(paths: List<&2, String>, +prefix: Nat) -> List<&2, String>:
  match paths:
    case Nil{}: []
    case SNil{} <> rest: names(rest, prefix)
    case +path <> rest:
      +tail = names(rest, prefix)
      accepted = String.ends_with(path, ".bend") || String.ends_with(path, ".c") || String.ends_with(path, ".js")
      Text.choose(List<&2, String>, accepted, String.drop(path, prefix) <> tail, tail)

def convert(+modern: Bool, +path: String, +raw: String, modules: Source.Modules) -> IO(String):
  Lex.select(IO(String), modern && String.ends_with(path, ".bend"),
    _ => Source.adapted(path, raw, modules), _ => do IO<String>: return raw)

type FileEntry is Data:
  FileEntry{name: String, contents: String, digest: String}

def add_file(readable: Bool, +path: String, name: String, modern: Bool, modules: Source.Modules,
             rest: IO(List<&2, FileEntry>)) -> IO(List<&2, FileEntry>):
  match readable:
    case False{}: rest
    case True{}:
      do IO<List<&2, FileEntry>>:
        raw : String <- Host.read(path)
        +contents : String <- convert(modern, path, raw, modules)
        digest : String <- Hash.digest(contents, 64n)
        remaining : List<&2, FileEntry> <- rest
        return FileEntry{name, contents, digest} <> remaining

def sources(paths: List<&2, String>, +root: String, +modern: Bool, +modules: Source.Modules) -> IO(List<&2, FileEntry>):
  match paths:
    case Nil{}:
      do IO<List<&2, FileEntry>>:
        return []
    case +name <> rest:
      do IO<List<&2, FileEntry>>:
        +path : String = root ++ "/" ++ name
        readable : Bool <- Host.is_file(path)
        add_file(readable, path, name, modern, modules, sources(rest, root, modern, modules))

def manifest(inputs: List<&2, FileEntry>) -> String:
  match inputs:
    case Nil{}: ""
    case FileEntry{name, _, digest} <> rest: digest ++ " " ++ name ++ "\n" ++ manifest(rest)

def directories(inputs: List<&2, FileEntry>, +root: String, +items: List<&2, String>) -> List<&2, String>:
  match inputs:
    case Nil{}: items
    case FileEntry{name, _, _} <> rest:
      +directory = Host.parent(root ++ "/" ++ name)
      directories(rest, root, Text.choose(List<&2, String>, List.contains(~String, ~String.eq, items, directory),
        items, directory <> items))

def write(inputs: List<&2, FileEntry>, +root: String) -> IO(Unit):
  match inputs:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case FileEntry{name, contents, _} <> rest:
      do IO<Unit>:
        Host.write(root ++ "/" ++ name, contents)
        write(rest, root)

def discard(temporary: String) -> IO(Unit):
  Host.command("find", [temporary, "-depth", "-delete"])

def publish_result(code: U32, +temporary: String, destination: String) -> IO(Unit):
  match code:
    case 0:
      do IO<Unit>:
        return Unit{}
    case _:
      do IO<Unit>:
        installed : Bool <- Host.is_file(destination ++ "/manifest")
        discard(temporary)
        Lex.select(IO(Unit), installed, _ => do IO<Unit>: return Unit{},
          _ => IO.die(Unit, code, "Could not install the Bend framework package"))

def write_package(+store: String, +destination: String, +inputs: List<&2, FileEntry>, manifest: String) -> IO(Unit):
  do IO<Unit>:
    Host.command("mkdir", ["-p", "--", store])
    +temporary : String <- IO.try(String, Host.temporary_directory(store ++ "/.package-"))
    Host.command("mkdir", "-p" <> "--" <> Hash.argv(directories(inputs, temporary, [temporary])))
    write(inputs, temporary)
    Host.write(temporary ++ "/manifest", manifest)
    code : U32 <- rename(temporary, destination)
    publish_result(code, temporary, destination)

def install(store: String, +destination: String, data: List<&2, FileEntry>, manifest: String) -> IO(Unit):
  do IO<Unit>:
    available : Bool <- Host.is_file(destination ++ "/manifest")
    Lex.select(IO(Unit), available, _ => do IO<Unit>: return Unit{},
      _ => write_package(store, destination, data, manifest))

def address(inputs: List<&2, FileEntry>, +key: String) -> List<&2, Sigma<&2, &2, String, _ => Json.Json>>:
  match inputs:
    case Nil{}: []
    case FileEntry{+name, _, _} <> rest:
      +tail = address(rest, key)
      Text.choose(List<&2, Sigma<&2, &2, String, _ => Json.Json>>, String.ends_with(name, ".bend"),
        (name, Json.Str{key ++ "/" ++ name}) <> tail, tail)

def project(+root: String, +store: String, modern: Bool) -> IO(Unit):
  +modules : Source.Modules = Source.Modules{root ++ "/libs/html/Html.bend", root ++ "/libs/sql/Sql.bend",
    root ++ "/libs/http/Transport.bend"}
  do IO<Unit>:
    discovered : String <- Host.run("find", [root ++ "/libs", root ++ "/src/Bwf", "(", "-type", "f", "-o", "-type", "l", ")", "-print0"])
    paths : List<&2, String> = names(String.split(discovered, Chr{0}), Nat.add(String.length(root), 1n))
    +inputs : List<&2, FileEntry> <- sources(List.sort(~String, ~String.is_le, paths), root, modern, modules)
    +entries : String = manifest(inputs)
    digest : String <- Hash.digest(entries, 64n)
    +key : String = "0x" ++ String.take(digest, 32n)
    install(store, store ++ "/" ++ key, inputs, entries)
    JsonIO.write(Json.Obj{address(inputs, key)})
