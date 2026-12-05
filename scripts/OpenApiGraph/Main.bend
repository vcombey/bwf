import Base
import ../Tooling/JsonFile.bend as JF
import ./Union.bend as Union
import ./Methods.bend as Methods
import ../OpenApiCode/SchemaGraph.bend as Graph
import ../Tooling/Worker.bend as Worker
import ../../libs/json/Json.bend as Json

type Step is Data:
  Step{answer: Result<&2, &2, String, Json.Json>, state: Json.Json}

def document(args: List<&2, Json.Json>, doc: Json.Json) -> Step:
  match args:
    case updated <> Nil{}: Step{Done{Json.Null{}}, updated}
    case _: Step{Fail{"Expected OpenAPI document"}, doc}

def dispatch(command: Worker.Command, +doc: Json.Json) -> Step:
  match command:
    case Worker.Invalid{error}: Step{Fail{error}, doc}
    case Worker.Call{"document", args}: document(args, doc)
    case Worker.Call{"methods", args}: Step{Methods.read(args), doc}
    case Worker.Call{"union", args}: Step{Union.query(args, doc), doc}
    case Worker.Call{"schema", args}: Step{Graph.query(args, doc, True{}), doc}
    case Worker.Call{"reference", args}: Step{Graph.query(args, doc, False{}), doc}
    case _: Step{Fail{"Unknown schema command"}, doc}

@unsafe
def respond(step: Step, file: File) -> IO(Unit):
  Step{result, updated} = step
  do IO<Unit>:
    Worker.response(result)
    input : Worker.Line <- Worker.read(file)
    serve(input, updated)

@unsafe
def serve(input: Worker.Line, doc: Json.Json) -> IO(Unit):
  match input:
    case (file, None{}): File.close(file)
    case (file, Some{Worker.Call{"contextFile",Json.Str{path} <> Nil{}}}):
      do IO<Unit>:
        value : Json.Json <- JF.read(path)
        respond(Step{Done{Json.Null{}},value},file)
    case (file, Some{command}): respond(dispatch(command, doc), file)

def main() -> IO(Unit):
  do IO<Unit>:
    stdin : File <- IO.try(File, File.open("/dev/stdin", "r"))
    input : Worker.Line <- Worker.read(stdin)
    serve(input, Json.Obj{[]})
