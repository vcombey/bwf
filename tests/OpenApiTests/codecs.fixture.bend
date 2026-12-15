import Base
import ./api.json as Api
import bend-web-framework@0.1.2.0/Json.bend as Json

def read(raw: String) -> Result<&2, &2, String, String>:
  do Result<&2, &2, String, String>:
    value : Json.Json <- Json.parse(raw)
    row : Api.Batch <- Api.read_json_Batch(value)
    Json.render(Api.json_Batch(row))

def check_rows(rows: List<&2, String>) -> IO(Unit):
  match rows:
    case raw <> rest:
      do IO<Unit>:
        IO.print(Result.default(&2, &2, String, String, read(raw), "!"))
        check_rows(rest)
    case Nil{}:
      do IO<Unit>:
        return Unit{}

def main() -> IO(Unit):
  do IO<Unit>:
    raw : String <- IO.try(String, IO.get_env("BWF_OPENAPI_CASES"))
    check_rows(String.split(raw, '\n'))
