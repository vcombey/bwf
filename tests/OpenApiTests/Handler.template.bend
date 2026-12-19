import Base
import ./service.json as Api
import bend-web-framework@0.1.2.0/Accept.bend as Accept
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Json.bend as Json

def view(config: Controller.Config) -> IO(Api.ViewResponse):
  do IO<Api.ViewResponse>:
    return Api.View200{"ready"}

def stored(format: Accept.Representation, record: Api.Message) -> Api.StoreResponse<format>:
  match format:
    case Accept.Json{}: Api.Store201{record, Unit{}}
    case Accept.Html{}: Api.Store303{Contract.To{url("/")}, Unit{}}

def store(config: Controller.Config, format: Accept.Representation, record: Api.Message) -> IO(Api.StoreResponse<format>):
  IO.pure(Api.StoreResponse<format>, stored(format, record))

def dispatch(op: Api.Operation) -> Api.Handler(op):
  match op:
    case Api.OnView{}: view
    case Api.OnStore{}: store

def read(raw: Result<&2, &2, String, Http.Request>) -> Result<&2, &2, String, String>:
  do Result<&2, &2, String, String>:
    request : Http.Request <- raw
    typed : Api.Message <- Contract.read_body(~Api.Message, ~Api.read_json_Message, request)
    Json.render(Api.json_Message(typed))

def main() -> String:
  Result.default(&2, &2, String, String, read(Http.parse("POST /messages HTTP/1.1\r\nContent-Type: application/json; charset=utf-8\r\n\r\n{{body}}")), "rejected")
