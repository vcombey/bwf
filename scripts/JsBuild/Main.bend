import Base
import ../Tooling/Hash.bend as Hash
import ../Tooling/Host.bend as Host
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def selecting(-A: Type, condition: Bool, yes: Unit -> IO(A), no: Unit -> IO(A)) -> IO(A):
  match condition:
    case True{}: yes(Unit{})
    case False{}: no(Unit{})

def suffix_files(names: List<&2, String>, +directory: String, +suffix: String) -> List<&2, String>:
  match names:
    case Nil{}: []
    case +name <> rest:
      +tail = suffix_files(rest, directory, suffix)
      Text.choose(List<&2, String>, String.ends_with(name, suffix), (directory ++ "/" ++ name) <> tail, tail)

def library_sources(+root: String, libraries: List<&2, String>) -> IO(List<&2, String>):
  match libraries:
    case Nil{}:
      do IO<List<&2, String>>:
        return []
    case library <> rest:
      do IO<List<&2, String>>:
        +directory : String = "libs/" ++ library ++ "/effs"
        names : List<&2, String> <- Host.directory_names(root ++ "/" ++ directory)
        tail : List<&2, String> <- library_sources(root, rest)
        return List.append(&2, String, suffix_files(names, directory, ".c"), tail)

def inputs(+root: String) -> IO(List<&2, String>):
  do IO<List<&2, String>>:
    headers : List<&2, String> <- Host.directory_names(root ++ "/node_modules/node-api-headers/include")
    libraries : List<&2, String> <- Host.directory_names(root ++ "/libs")
    sources : List<&2, String> <- library_sources(root, libraries)
    application : List<&2, String> <- Host.directory_names(root ++ "/src/Bwf/effs")
    return List.sort(~String, ~String.is_le, "scripts/bun/effects.c" <> List.append(&2, String,
      suffix_files(headers, "node_modules/node-api-headers/include", ".h"),
      List.append(&2, String, sources, suffix_files(application, "src/Bwf/effs", ".c"))))

def flags(os: String, headers: String) -> List<&2, String>:
  platform = Text.choose(List<&2, String>, String.eq(String.trim(os), "Darwin"),
    ["-undefined", "dynamic_lookup"], ["-ldl"])
  "-std=gnu11" <> "-O2" <> "-shared" <> "-fPIC" <> "-pthread" <> "-I" <> headers <> platform

def replace_module(source: String, +name: String) -> String:
  match source:
    case SNil{}: ""
    case SCon{+c, +rest}:
      substitute = String.starts_with(SCon{c, rest}, "BWF_EFFECTS_MODULE")
      Text.choose(String, substitute, Json.quote("./" ++ name) ++ String.drop(rest, 17n),
        SCon{c, replace_module(rest, name)})

def install_module(+root: String, +scratch: String, +destination: String, +name: String,
                   options: List<&2, String>) -> IO(Unit):
  +object = destination ++ "/" ++ name
  do IO<Unit>:
    cached : Bool <- Host.is_file(object)
    selecting(Unit, cached, _ => do IO<Unit>: return Unit{}, _ =>
      do IO<Unit>:
        +temporary : String = scratch ++ "/" ++ name
        Host.command("clang", Hash.argv((root ++ "/scripts/bun/effects.c") <>
          List.append(&2, String, options, ["-o", temporary])))
        Host.command("mv", ["-f", "--", temporary, object]))

def compile_module(+root: String, scratch: String, output: String, headers: String) -> IO(String):
  do IO<String>:
    version : String <- Host.run("clang", ["--version"])
    os : String <- Host.run("uname", ["-s"])
    arch : String <- Host.run("uname", ["-m"])
    sdk : String <- Host.environment("SDKROOT", "")
    deployment : String <- Host.environment("MACOSX_DEPLOYMENT_TARGET", "")
    files : List<&2, String> <- inputs(root)
    manifest : String <- Hash.checksums(root, files)
    +options : List<&2, String> = flags(os, headers)
    hash : String <- Hash.digest(String.join([version, arch, sdk, deployment, String.join(options, "\n"), manifest], "\n"), 20n)
    +name : String = "bwf-effects-" ++ hash ++ ".node"
    install_module(root, scratch, Host.parent(output), name, options)
    return name

def module_name(+root: String, +output: String, +scratch: String, headers: String) -> IO(String):
  do IO<String>:
    +module_path : String = root ++ "/runtime/effects.node"
    packaged : Bool <- Host.is_file(module_path)
    selecting(String, packaged, _ =>
      do IO<String>:
        digest : String <- Hash.file(module_path)
        +name : String = "bwf-effects-" ++ String.take(digest,20n) ++ ".node"
        +dest : String = Host.parent(output) ++ "/" ++ name
        Host.command("cp", [module_path, scratch ++ "/" ++ name])
        Host.command("mv", ["-f", "--", scratch ++ "/" ++ name, dest])
        return name, _ => compile_module(root,scratch,output,headers))

def bundle(+root: String, +entry: String, +output: String, headers: String) -> IO(Unit):
  +scratch = Host.parent(entry)
  do IO<Unit>:
    name : String <- module_name(root,output,scratch,headers)
    runtime : String <- Host.read(root ++ "/scripts/bun/runtime.js")
    +prefix : String = scratch ++ "/runtime-prefix.js"
    +script : String = scratch ++ "/with-effects.js"
    Host.write(prefix, replace_module(runtime, name) ++ "\n")
    Host.command("bun", [root ++ "/scripts/bun/patch-scheduler.js", entry])
    Host.command("sh", ["-c", "cat \"$1\" \"$2\" > \"$3\"", "bwf-js", prefix, entry, script])
    Host.command("mv", ["-f", "--", script, output])

def with_effects(+root: String, entry: String, output: String) -> IO(Unit):
  +headers = root ++ "/node_modules/node-api-headers/include"
  do IO<Unit>:
    present : Bool <- Host.is_file(headers ++ "/node_api.h")
    selecting(Unit, present, _ => bundle(root, entry, output, headers),
      _ => IO.die(Unit, 1, "Missing Node-API headers for Bun. Run npm ci first."))

def finish(scan: U32 & (String & String), root: String, entry: String, output: String) -> IO(Unit):
  match scan:
    case (0, _): with_effects(root, entry, output)
    case (1, _): Host.command("mv", ["-f", "--", entry, output])
    case _:
      do IO<Unit>:
        _ : String <- Host.process_result(scan)
        return Unit{}

def publish(root: String, +entry: String, output: String) -> IO(Unit):
  do IO<Unit>:
    result : U32 & (String & String) <- IO.try(U32 & (String & String),
      Process.run("grep", ["-Fq", "-e", "bwf_effect(\"", "--", entry], "", 4096, 10000))
    finish(result, root, entry, output)

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> root <> entry <> output <> Nil{}: publish(root, entry, output)
    case _: IO.die(Unit, 1, "Expected project root, emitted JavaScript and destination")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
