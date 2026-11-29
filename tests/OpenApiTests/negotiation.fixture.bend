import Base
import ./negotiation.json as Api
import ../../../libs/html/Html.bend as Html
import ../../../libs/http/Http.bend as Http
import ../../../libs/http/Text.bend as Text
import ../../../src/Bwf/Controller.bend as Controller
import ../../../src/Bwf/RefreshStream.bend as RefreshStream

def preview_body(fragment: Bool, headers: Api.Preview200Headers) -> Api.PreviewResponse:
  match fragment:
    case True{}: Api.Preview200Fragment{_ => Html.Text{"fragment"}, _ => "incorrect JSON from fragment", headers}
    case False{}: Api.Preview200{_ => ("Preview", Html.Text{"page"}), _ => "JSON page", headers}

def preview(config: Controller.Config, fragment: Bool) -> IO(Api.PreviewResponse):
  IO.pure(Api.PreviewResponse, preview_body(fragment, Api.Preview200Headers{Api.Preview200HeadersVaryValue{"Origin, accept", Unit{}}}))

def request(fields: List<&2, Text.Field>) -> IO(Http.Response):
  do IO<Http.Response>:
    response : Controller.Response <- Api.run_preview(preview, Controller.Config{"", "/login", False{}}, Unit{},
      Http.Request{"GET", "/preview", [], fields, ""})
    return Controller.finish(~(title => body => body), response)

def expect(ok: Bool) -> IO(Unit):
  match ok:
    case True{}: IO.pure(Unit, Unit{})
    case False{}: IO.die(Unit, 1, "Unexpected negotiated response")

def check(response: Http.Response, type_prefix: String, expected: String) -> IO(Unit):
  Http.Response{status, +headers, body} = response
  media = Text.value_or(Text.lookup(headers, "Content-Type"), "")
  vary = Text.value_or(Text.lookup(headers, "Vary"), "")
  expect(U32.is_eq(status, 200) && String.starts_with(media, type_prefix) && String.contains(body, expected)
    && String.eq(vary, "Accept, HX-Request, HX-History-Restore-Request, Origin"))

def main() -> IO(Unit):
  do IO<Unit>:
    fragment : Http.Response <- request([Text.Field{"hx-request", "true"}])
    check(fragment, "text/html", "fragment")
    history : Http.Response <- request([Text.Field{"hx-request", "true"}, Text.Field{"hx-history-restore-request", "true"}])
    check(history, "text/html", "<!doctype html>page")
    json : Http.Response <- request([Text.Field{"accept", "application/json"}, Text.Field{"hx-request", "true"}])
    check(json, "application/json", "\"JSON page\"")
    replay : Http.Response <- request(RefreshStream.original_fields(Http.Request{"GET", "/_bwf/live", [], [Text.Field{"accept", "application/json"}], ""}))
    check(replay, "text/html", "<!doctype html>page")
    IO.print("PASS negotiation for HTML, fragments, history restore, JSON and Auto Refresh")
