import Base
import ./JsonIO.bend as JsonIO
import ../../libs/json/Json.bend as Json

def Output() -> Type:
  Result<&2, &2, String, Json.Json>

type Command is Data:
  Invalid{message: String}
  Call{name: String, args: List<&2, Json.Json>}

def parse(result: Output) -> Command:
  match result:
    case Done{Json.Arr{Json.Str{name} <> args}}: Call{name, args}
    case Fail{error}: Invalid{error}
    case _: Invalid{"Expected a command"}

def response(result: Output) -> IO(Unit):
  match result:
    case Fail{error}: JsonIO.write(Json.Arr{[Json.Str{"error"}, Json.Str{error}]})
    case Done{value}: JsonIO.write(Json.Arr{[Json.Str{"ok"}, value]})

def Line() -> Type:
  File & Maybe<&2, Command>

def line(input: File & Result<&1, &1, U32 & String, String>) -> IO(Line):
  match input:
    case (file, Done{SNil{}}):
      do IO<Line>:
        return (file, None{})
    case (file, Done{text}):
      do IO<Line>:
        return (file, Some{parse(Json.parse(text))})
    case (file, Fail{(code, error)}):
      do IO<Line>:
        File.close(file)
        IO.die(Line, code, error)

def read(file: File) -> IO(Line):
  do IO<Line>:
    input : File & Result<&1, &1, U32 & String, String> <- File.read_line(file, 67108864)
    line(input)
