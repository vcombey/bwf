import Base
import ../../libs/json/Json.bend as Json

@unsafe
def stream(work: List<&2, Json.Work>) -> IO(Unit):
  match work:
    case Nil{}: IO.write("\n")
    case Json.Raw{text} <> rest:
      do IO<Unit>:
        IO.write(text)
        stream(rest)
    case Json.Value{Json.Arr{items}} <> rest:
      stream(Json.Raw{"["} <> List.append(&2, Json.Work, Json.array_work(items), Json.Raw{"]"} <> rest))
    case Json.Value{Json.Obj{fields}} <> rest:
      stream(Json.Raw{"{"} <> List.append(&2, Json.Work, Json.object_work(fields), Json.Raw{"}"} <> rest))
    case Json.Value{scalar} <> rest:
      do IO<Unit>:
        text : String <- IO.pass(String, scalar_text(Json.render(scalar)))
        IO.write(text)
        stream(rest)

def scalar_text(result: Result<&2, &2, String, String>) -> Result<&1, &1, U32 & String, String>:
  match result:
    case Done{text}: Done{text}
    case Fail{error}: Fail{(1, error)}

def write_encoded(encoded: Result<&2, &2, String, String>, value: Json.Json) -> IO(Unit):
  match encoded:
    case Done{text}: IO.print(text)
    case Fail{_}: stream([Json.Value{value}])

def write(+value: Json.Json) -> IO(Unit):
  write_encoded(Json.render(value), value)


@unsafe
def complete(result: Json.Render) -> String:
  match result:
    case Json.Rendered{text}: text
    case Json.Remainder{rest,chunks}: complete(Json.collect(100000n,rest,chunks))

def encode(value: Json.Json) -> String:
  complete(Json.collect(100000n,[Json.Value{value}],[]))
