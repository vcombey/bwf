import Base
import ../../libs/http/Text.bend as Text

def is_file(path: String) -> IO(Bool):
  import "./is_file.c"

def executable(path: String) -> IO(Bool):
  import "./executable.c"

def directory_names(path: String) -> IO(List<&2, String>):
  import "./directory_names.c"

def canonical_path(path: String) -> IO(String):
  import "./canonical_path.c"

def temporary_directory(prefix: String) -> IO(Result<&1, &1, U32 & String, String>):
  import "./temporary_directory.c"

def value_or(result: Result<&1, &1, U32 & String, String>, fallback: String) -> String:
  match result:
    case Done{value}: value
    case Fail{_}: fallback

def environment(name: String, fallback: String) -> IO(String):
  do IO<String>:
    result : Result<&1, &1, U32 & String, String> <- IO.get_env(name)
    return value_or(result, fallback)

def read_contents(pair: File & Result<&1, &1, U32 & String, String>) -> IO(String):
  (file, contents) = pair
  do IO<String>:
    File.close(file)
    IO.pass(String, contents)

def read_sized(pair: File & Result<&1, &1, U32 & String, U32>) -> IO(String):
  (file, size) = pair
  do IO<String>:
    bytes : U32 <- IO.pass(U32, size)
    contents : File & Result<&1, &1, U32 & String, String> <- File.read(file, bytes)
    read_contents(contents)

def read(path: String) -> IO(String):
  do IO<String>:
    file : File <- IO.try(File, File.open(path, "r"))
    sized : File & Result<&1, &1, U32 & String, U32> <- File.size(file)
    read_sized(sized)

def write_contents(pair: File & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (file, result) = pair
  do IO<Unit>:
    File.close(file)
    IO.pass(Unit, result)

def write(path: String, contents: String) -> IO(Unit):
  do IO<Unit>:
    file : File <- IO.try(File, File.open(path, "w"))
    result : File & Result<&1, &1, U32 & String, Unit> <- File.write(file, contents)
    write_contents(result)

def process_output(+code: U32, streams: String & String) -> IO(String):
  (out, +errors) = streams
  Text.choose(IO(String), U32.is_eq(code, 0), do IO<String>: return out,
    IO.die(String, code, Text.choose(String, String.is_empty(errors), "Command failed", String.trim(errors))))

def process_result(result: U32 & (String & String)) -> IO(String):
  (code, streams) = result
  process_output(code, streams)

def run_for(program: String, arguments: List<String>, milliseconds: U32) -> IO(String):
  do IO<String>:
    result : U32 & (String & String) <- IO.try(U32 & (String & String),
      Process.run(program, arguments, "", 67108864, milliseconds))
    process_result(result)

def run(program: String, arguments: List<String>) -> IO(String):
  run_for(program,arguments,120000)

def command(program: String, arguments: List<String>) -> IO(Unit):
  do IO<Unit>:
    _ : String <- run(program, arguments)
    return Unit{}

def parent_part(folder: String & String, absolute: Bool) -> String:
  (_, reversed_parent) = folder
  match reversed_parent absolute:
    case SNil{} True{}: "/"
    case SNil{} False{}: "."
    case _ _: String.reverse(reversed_parent)

def parent(+path: String) -> String:
  parent_part(Text.split_first(String.reverse(path), '/'), String.starts_with(path, "/"))
