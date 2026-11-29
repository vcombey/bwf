import Base
import ../../scripts/Tooling/JsonIO.bend as JsonIO
import ../../scripts/Tooling/Binary.bend as Binary
import ../../scripts/Tooling/Channel.bend as C
import ../../scripts/Tooling/Document.bend as Doc
import ../../libs/json/Json.bend as Json

def start(+root: String) -> IO(C.Channel):
  do IO<C.Channel>:
    binary : String <- Binary.path(root,"OpenApi")
    C.spawn([binary,"--worker",root])

type Answer is Data:
  Ok{value: Json.Json}
  Error{message: String}

def decoded(worker: C.Channel, raw: Result<&2,&2,String,Json.Json>) -> IO(C.Channel & Answer):
  match raw:
    case Done{Json.Arr{Json.Str{"ok"} <> value <> Nil{}}}:
      do IO<C.Channel & Answer>:
        return (worker,Ok{value})
    case Done{Json.Arr{Json.Str{"error"} <> Json.Str{message} <> Nil{}}}:
      do IO<C.Channel & Answer>:
        return (worker,Error{message})
    case _: IO.die(C.Channel & Answer,1,"OpenAPI worker returned an invalid response")

def received(reply: C.Channel & String) -> IO(C.Channel & Answer):
  (channel,line) = reply
  decoded(channel,Json.parse(line))

def ask(worker: C.Channel, name: String, params: List<&2,Json.Json>) -> IO(C.Channel & Answer):
  do IO<C.Channel & Answer>:
    reply : C.Channel & String <- C.exchange(worker,JsonIO.encode(Json.Arr{Json.Str{name} <> params}))
    received(reply)

def at(row: Json.Json, i: Nat) -> Json.Json:
  Maybe.default(&2,Json.Json,List.get(&2,Json.Json,Doc.items(row),i),Json.Null{})

def success(a: Answer) -> IO(Json.Json):
  match a:
    case Ok{v}:
      do IO<Json.Json>:
        return v
    case Error{e}: IO.die(Json.Json,1,e)
