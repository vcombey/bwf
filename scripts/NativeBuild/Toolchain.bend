import Base
import ./Files.bend as Files
import ../Tooling/Host.bend as Host
import ../Tooling/Hash.bend as Hash
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

def overridden(names: List<&2, String>) -> IO(Bool):
  match names:
    case Nil{}:
      do IO<Bool>:
        return False{}
    case name <> rest:
      do IO<Bool>:
        value : String <- Host.environment(name, "")
        Lex.select(IO(Bool), String.is_empty(value), _ => overridden(rest), _ => do IO<Bool>: return True{})

def digits(text: String) -> Bool:
  match text:
    case SNil{}: True{}
    case SCon{c, tail}: Char.is_digit(c) && digits(tail)

def clangs(names: List<&2, String>, +dir: String) -> IO(List<&2, String>):
  match names:
    case Nil{}:
      do IO<List<&2, String>>:
        return []
    case +name <> rest:
      +number = String.drop(name, 6n)
      do IO<List<&2, String>>:
        +tail : List<&2, String> <- clangs(rest, dir)
        Lex.select(IO(List<&2, String>), String.starts_with(name, "clang-") && Bool.not(String.is_empty(number)) && digits(number), _ =>
          do IO<List<&2, String>>:
            +path : String = dir ++ "/" ++ name
            present : Bool <- Host.is_file(path)
            return Text.choose(List<&2, String>, present, path <> tail, tail), _ => do IO<List<&2, String>>: return tail)

def candidates(paths: List<&2, String>) -> IO(List<&2, String>):
  match paths:
    case Nil{}:
      do IO<List<&2, String>>:
        return []
    case +entry <> rest:
      +dir = Text.choose(String, String.is_empty(entry), ".", entry)
      do IO<List<&2, String>>:
        names : List<&2, String> <- Host.directory_names(dir)
        local : List<&2, String> <- clangs(names, dir)
        others : List<&2, String> <- candidates(rest)
        return List.append(&2, String, local, others)

def system_tool(name: String) -> IO(String):
  do IO<String>:
    path : String <- Host.run("sh", ["-c", "command -v \"$1\"", "bwf", name])
    Host.canonical_path(String.trim(path))

def sdk_files(+path: String, names: List<&2, String>) -> IO(List<&2, String>):
  match names:
    case Nil{}:
      do IO<List<&2, String>>:
        return []
    case +name <> rest:
      do IO<List<&2, String>>:
        found : Bool <- Host.is_file(path ++ "/" ++ name)
        +tail : List<&2, String> <- sdk_files(path, rest)
        return Text.choose(List<&2, String>, found, name <> tail, tail)

def sdk(+clang: String, mac: Bool) -> IO(String & String):
  Lex.select(IO(String & String), mac && String.eq(clang, "/usr/bin/clang"), _ =>
    do IO<String & String>:
      cc : String <- Host.run("/usr/bin/xcrun", ["--find", "clang"])
      raw : String <- Host.run("/usr/bin/xcrun", ["--show-sdk-path"])
      +path : String = String.trim(raw)
      files : List<&2, String> <- sdk_files(path, ["SDKSettings.json", "SDKSettings.plist"])
      hashes : String <- Hash.checksums(path, files)
      return (String.trim(cc), path ++ "\n" ++ hashes), _ => do IO<String & String>: return (clang, ""))

def contents(+distribution: String) -> IO(String):
  do IO<String>:
    result : String <- Host.run("sh", ["-c",
      "cd \"$1\" && find . \\( -type f -o -type l \\) -print0", "bwf", distribution])
    names : List<&2, String> = List.filter(~String, ~(name => Bool.not(String.is_empty(name))), String.split(result, Chr{0}))
    Hash.checksums(distribution, List.sort(~String, ~String.is_le, names))

def finger(sdk: String & String, +compiler: String, base: String) -> IO(String):
  (clang, settings) = sdk
  do IO<String>:
    host : String <- Host.run("uname", ["-a"])
    path : String <- Host.environment("PATH", "/bin:/usr/bin")
    cc : List<&2, String> <- candidates(String.split(path, ':'))
    tools : String <- Files.identities(compiler <> clang <> cc)
    deployment : String <- Host.environment("MACOSX_DEPLOYMENT_TARGET", "")
    cuda : Bool <- Host.is_file("/usr/local/cuda/include/nvrtc.h")
    module_hashes : String <- contents(base)
    Hash.digest(String.join([host, tools, deployment, U32.show(Bool.to_u32(cuda)), settings, module_hashes], "\n"), 64n)

def installed(+compiler: String) -> IO(String):
  +distribution = Host.parent(Host.parent(compiler)) ++ "/bend2"
  do IO<String>:
    found : Bool <- Host.is_file(distribution ++ "/base.bend")
    Lex.select(IO(String), found, _ =>
      do IO<String>:
        clang : String <- system_tool("clang")
        os : String <- Host.run("uname", ["-s"])
        info : String & String <- sdk(clang, String.eq(String.trim(os), "Darwin"))
        finger(info, compiler, distribution), _ => do IO<String>: return "")

def key(+compiler: String) -> IO(String):
  do IO<String>:
    disabled : Bool <- overridden(["CC", "CUDA_HOME", "CPATH", "C_INCLUDE_PATH", "CPLUS_INCLUDE_PATH", "OBJC_INCLUDE_PATH",
      "LIBRARY_PATH", "SDKROOT", "DEVELOPER_DIR", "TOOLCHAINS"])
    Lex.select(IO(String), disabled, _ => do IO<String>: return "", _ =>
      do IO<String>:
        path : String <- Lex.select(IO(String), String.is_empty(compiler), _ => system_tool("bend"), _ => Host.canonical_path(compiler))
        installed(path))
