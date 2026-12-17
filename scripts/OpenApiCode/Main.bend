import Base
import ./Replies.bend as Replies
import ./JsonCode.bend as JsonCode
import ./JsonRecord.bend as JsonRecord
import ./JsonUnion.bend as JsonUnion
import ./Scalar.bend as Scalar
import ./Schema.bend as Schema
import ./Module.bend as Module
import ../Tooling/Worker.bend as Worker
import ../../libs/json/Json.bend as Json

def Output() -> Type:
  Result<&2, &2, String, Json.Json>

def scalar(args: List<&2, Json.Json>) -> Output:
  match args:
    case spec <> Json.Str{component} <> Json.Str{suggested} <> Json.Boolean{segment} <> Json.Boolean{header} <> Json.Boolean{shared} <> Nil{}:
      Scalar.build(spec, component, suggested, segment, header, shared)
    case _: Fail{"Invalid scalar descriptor"}

def accepts(args: List<&2, Json.Json>) -> Output:
  match args:
    case spec <> Json.Str{text} <> Nil{}: Scalar.accepts(spec, text)
    case _: Fail{"Invalid scalar witness"}

def nullable(args: List<&2, Json.Json>) -> Output:
  match args:
    case spec <> Nil{}: Done{Schema.describe(Schema.nullable(spec))}
    case _: Fail{"Invalid nullable schema"}

def json_codec(args: List<&2, Json.Json>) -> Output:
  match args:
    case Json.Str{"record"} <> Json.Str{name} <> data <> Nil{}: Done{JsonCode.description(JsonRecord.build(name, data))}
    case Json.Str{"union"} <> Json.Str{name} <> data <> Nil{}: Done{JsonCode.description(JsonUnion.build(name, data))}
    case _: JsonCode.build(args)

def dispatch(command: String, args: List<&2, Json.Json>) -> Output:
  match command:
    case "response": Replies.build(args)
    case "json": json_codec(args)
    case "module":
      do Result<&2, &2, String, Json.Json>:
        code : String <- Module.source(args,False{})
        return Json.Str{code}
    case "dev_module":
      do Result<&2, &2, String, Json.Json>:
        code : String <- Module.source(args,True{})
        return Json.Str{code}
    case "scalar": scalar(args)
    case "accepts": accepts(args)
    case "nullable": nullable(args)
    case _: Fail{"Unknown OpenAPI command"}

def execute(command: Worker.Command) -> Output:
  match command:
    case Worker.Invalid{error}: Fail{error}
    case Worker.Call{name, args}: dispatch(name, args)

# Encode generated modules in chunks so the JSON string fits the Bun stack.
@unsafe
def write_source(+source: String) -> IO(Unit):
  match source:
    case SNil{}: IO.print("\"]")
    case _:
      do IO<Unit>:
        IO.write(Json.escape(String.take(source, 1024n)))
        write_source(String.drop(source, 1024n))

def response(output: Output) -> IO(Unit):
  match output:
    case Done{Json.Str{source}}:
      do IO<Unit>:
        IO.write("[\"ok\",\"")
        write_source(source)
    case other: Worker.response(other)

@unsafe
def serve(input: Worker.Line) -> IO(Unit):
  match input:
    case (file, None{}): File.close(file)
    case (file, Some{command}):
      do IO<Unit>:
        response(execute(command))
        line : Worker.Line <- Worker.read(file)
        serve(line)

def main() -> IO(Unit):
  do IO<Unit>:
    stdin : File <- IO.try(File,File.open("/dev/stdin","r"))
    input : Worker.Line <- Worker.read(stdin)
    serve(input)
