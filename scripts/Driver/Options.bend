import Base
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def help() -> String:
  "Usage: bwf {dev,check,build,serve,sync,migrate,test,install-compiler,guide,static} [options]\n" ++
  "       bwf db {check,reset [--no-fixtures],dump,console}\n" ++
  "       bwf fmt [--check] [FILE | DIRECTORY ...]\n" ++
  "       bwf new DIRECTORY | doctor | --version | self-update\n" ++
  "       bwf upgrade [VERSION] [--apply] | migrate-project [--apply]\n\n" ++
  "dev: --port N (strict, overrides BWF_PORT), --json, --verbose\n" ++
  "--entry PATH              Bend entry point\n--output PATH             Compiled artifact or static output directory\n" ++
  "--base-path PATH          Mount static URLs under a prefix, e.g. /bwf\n" ++
  "--target {js,native}      Compiler backend (dev and static default to js)\n--fresh                   Force native recompilation\n" ++
  "--framework-package       Use the project-local Bend package cache\n--no-typecheck-cache      Use the stock compiler for development"

def names() -> List<&2, String>:
  ["dev", "check", "build", "serve", "sync", "migrate", "test", "install-compiler", "guide", "static"]

def contains(values: List<&2, String>, key: String) -> Bool:
  List.contains(~String, ~String.eq, values, key)

type Options is Data:
  Options{command: String, entry: String, output: String, target: String, fresh: Bool, package: Bool, stock: Bool, base_path: String}

def member(+fields: Json.Json, key: String) -> String:
  Doc.text(Doc.get(fields, key))

def js(+name: String) -> Bool:
  String.ends_with(name,".js") || String.ends_with(name,".cjs") || String.ends_with(name,".mjs")

def require(ok: Bool, message: String) -> Result<&2, &2, String, Unit>:
  match ok:
    case True{}: Done{Unit{}}
    case False{}: Fail{message}

def validate(+v: Json.Json) -> Result<&2, &2, String, Options>:
  +cmd = member(v,"command")
  +target = member(v,"--target")
  +entry = member(v,"--entry")
  +output = member(v,"--output")
  +base_path = member(v,"--base-path")
  +fresh = Doc.truth(Doc.get(v,"--fresh"))
  +pkg = Doc.truth(Doc.get(v,"--framework-package"))
  +stock = Doc.truth(Doc.get(v,"--no-typecheck-cache"))
  +dev = String.eq(cmd,"dev")
  +backend = Text.choose(String, String.is_empty(target), Text.choose(String, dev || String.eq(cmd,"static") || js(output), "js","native"), target)
  do Result<&2, &2, String, Options>:
    _ : Unit <- require(contains(names(),cmd), "Expected a Bwf command")
    _ : Unit <- require(contains(["js","native"],backend), "Expected --target js or native")
    _ : Unit <- require(Bool.not(stock) || dev, "--no-typecheck-cache applies to dev")
    _ : Unit <- require(Bool.not(pkg) || contains(["dev","serve","build","check","static"],cmd), "--framework-package applies to check, build, dev, serve and static")
    _ : Unit <- require(String.is_empty(base_path) || String.eq(cmd,"static"), "--base-path applies to static")
    _ : Unit <- require(String.is_empty(target) || contains(["build","dev","serve","test","static"],cmd), "--target applies to build, dev, serve, test and static")
    _ : Unit <- require(Bool.not(String.eq(target,"native") && Bool.not(String.eq(cmd,"static")) && js(output)), "Choose a native output filename without the JavaScript suffix")
    _ : Unit <- require(Bool.not(contains(["dev","serve"],cmd) && String.ends_with(output,".mjs")), "Use .js for a runnable server. Bend emits an importable library for .mjs.")
    return Options{cmd,entry,output,backend,fresh,pkg,stock,base_path}

def copy(xs: List<String>) -> List<&2, String>:
  match xs:
    case Nil{}: []
    case h <> t: h <> copy(t)

def Parsed() -> Type:
  Result<&2, &2, String, Options>

def takes_value(key: String) -> Bool:
  contains(["--entry","--output","--target","--base-path"],key)

@unsafe
def next(+key: String, args: List<&2, String>, fields: Doc.Fields) -> Parsed:
  match args:
    case +value <> rest:
      Lex.select(Parsed, String.starts_with(value,"--"), _ => Fail{key ++ " requires a value"}, _ =>
        parse(rest,Doc.put(fields,key,Json.Str{value})))
    case _: Fail{key ++ " requires a value"}

@unsafe
def flag(parts: String & String, +raw: String, +args: List<&2, String>, +fields: Doc.Fields) -> Parsed:
  (+key, value) = parts
  Lex.select(Parsed, takes_value(key), _ => Lex.select(Parsed, String.contains(raw,"="), _ =>
    parse(args,Doc.put(fields,key,Json.Str{value})), _ => next(key,args,fields)), _ =>
    Lex.select(Parsed, contains(["--fresh","--framework-package","--no-typecheck-cache"],raw), _ =>
      parse(args,Doc.put(fields,raw,Json.Boolean{True{}})), _ => Fail{"Unrecognized argument " ++ raw}))

@unsafe
def parse(+args: List<&2, String>, +fields: Doc.Fields) -> Parsed:
  match args:
    case Nil{}: validate(Json.Obj{fields})
    case +token <> +rest:
      Lex.select(Parsed, String.starts_with(token,"-"), _ => flag(Text.split_first(token,'='),token,rest,fields), _ =>
        Lex.select(Parsed, Maybe.is_some(&2,Json.Json,Json.get(fields,"command")), _ => Fail{"Unexpected argument " ++ token},
          _ => parse(rest,Doc.put(fields,"command",Json.Str{token}))))
