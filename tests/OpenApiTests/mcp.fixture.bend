import Base
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import ./service.json as Api
import bend-web-framework@0.1.2.0/Accept.bend as Accept
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Json.bend as Json
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Router.bend as Router

def view(config: Controller.Config) -> IO(Api.ViewResponse):
  IO.pure(Api.ViewResponse, Api.View200{"ready"})

def stored(format: Accept.Representation, record: Api.Message) -> Api.StoreResponse<format>:
  match format:
    case Accept.Json{}: Api.Store201{record, Unit{}}
    case Accept.Html{}: Api.Store303{Contract.To{url("/")}, Unit{}}

def store(config: Controller.Config, format: Accept.Representation, record: Api.Message) -> IO(Api.StoreResponse<format>):
  IO.pure(Api.StoreResponse<format>, stored(format, record))

def handler(op: Api.Operation) -> Api.Handler(op):
  match op:
    case Api.OnView{}: view
    case Api.OnStore{}: store

def assert_response(expected: U32, text: String, response: Http.Response) -> IO(Unit):
  Http.Response{+status, _, +body} = response
  Text.choose(IO(Unit), U32.is_eq(status, expected) && String.contains(body, text), IO.pure(Unit, Unit{}),
    IO.die(Unit, 1, "Unexpected MCP response " ++ U32.show(status) ++ " " ++ body))

def post(method: String, params: String, headers: List<&2, Text.Field>, status: U32, contains: String) -> IO(Unit):
  do IO<Unit>:
    response : Http.Response <- Router.dispatch(~(body => body), Api.mount_mcp(~handler, [Api.McpStore{}]) <> Api.mount(~handler),
      Controller.Config{"", "/login", False{}}, Http.Request{"POST", "/mcp", [], Text.Field{"content-type", "application/json"} <> headers,
        "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":" ++ Json.quote(method) ++ ",\"params\":" ++ params ++ "}"})
    assert_response(status, contains, response)

def main() -> IO(Unit):
  do IO<Unit>:
    post("initialize", "{}", [], 200, "2025-06-18")
    post("tools/list", "{}", [], 200, "\"outputSchema\"")
    post("tools/call", "{\"name\":\"store\",\"arguments\":{\"body\":{\"text\":\"hello\",\"labels\":[]}}}", [], 200,
      "\"structuredContent\":{\"text\":\"hello\",\"labels\":[]}")
    post("tools/call", "{\"name\":\"store\"}", [], 200, "Missing argument body")
    post("tools/call", "{\"name\":\"view\"}", [], 200, "Unknown tool")
    post("tools/list", "{}", [Text.Field{"origin", "https://invalid.example"}], 403, "Origin is not allowed")
    IO.print("PASS MCP projection and dispatch")
