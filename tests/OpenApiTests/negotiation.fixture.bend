import Base
import ./negotiation.json as Api
import ../../../libs/html/Html.bend as Html
import ../../../libs/http/Accept.bend as Accept
import ../../../libs/http/Http.bend as Http
import ../../../libs/http/Text.bend as Text
import ../../../src/Bwf/Controller.bend as Controller
import ../../../src/Bwf/RefreshStream.bend as RefreshStream

def layout(view: Html.Html) -> Html.Html:
  Html.Element{"html", [], [Html.Element{"head", [], [Html.Void{"meta", [Text.Field{"charset", "utf-8"}]},
    Html.Element{"title", [], [Html.Text{"Default"}]}, Html.Void{"link", [Text.Field{"href", "/base.css"}]}]}, Html.Element{"body", [], [view]}]}

def page() -> Html.Html:
  Html.Fragment{[Html.Fragment{[Html.Element{"head", [], [Html.Element{"title", [], [Html.Text{"Preview & test"}]},
    Html.Void{"meta", [Text.Field{"name", "description"}, Text.Field{"content", "Page metadata"}]}]}]}, Html.Text{"page"}]}

def preview_body(format: Accept.Representation, fragment: Bool, headers: Api.Preview200Headers) -> Api.PreviewResponse<format>:
  match format fragment:
    case Accept.Html{} True{}: Api.Preview200Fragment{Html.Fragment{[Html.Element{"head", [], [Html.Element{"title", [], [Html.Text{"Fragment title"}]}]}, Html.Text{"fragment"}]}, headers}
    case Accept.Html{} False{}: Api.Preview200{page(), headers}
    case Accept.Json{} False{}: Api.Preview200{"JSON page", headers}
    case Accept.Json{} True{}: Api.Preview200{"incorrect JSON from fragment", headers}

def preview(config: Controller.Config, format: Accept.Representation, fragment: Bool) -> IO(Api.PreviewResponse<format>):
  do IO<Api.PreviewResponse<format>>:
    return preview_body(format, fragment, Api.Preview200Headers{Api.Preview200HeadersVaryValue{"Origin, accept", Unit{}}})

def request(fields: List<&2, Text.Field>) -> IO(Http.Response):
  do IO<Http.Response>:
    response : Controller.Response <- Api.run_preview(preview, Controller.Config{"", "/login", False{}}, Unit{},
      Http.Request{"GET", "/preview", [], fields, ""})
    return Controller.finish(~layout, response)

def expect(ok: Bool) -> IO(Unit):
  match ok:
    case True{}:
      do IO<Unit>:
        return Unit{}
    case False{}: IO.die(Unit, 1, "Unexpected negotiated response")

def check(response: Http.Response, type_prefix: String, expected: String) -> IO(Unit):
  Http.Response{status, +headers, body} = response
  media = Text.value_or(Text.lookup(headers, "Content-Type"), "")
  vary = Text.value_or(Text.lookup(headers, "Vary"), "")
  expect(U32.is_eq(status, 200) && String.starts_with(media, type_prefix) && String.eq(body, expected)
    && String.eq(vary, "Accept, HX-Request, HX-History-Restore-Request, Origin"))

def document() -> String:
  "<!doctype html><html><head><meta charset=\"utf-8\"><link href=\"/base.css\"><title>Preview &amp; test</title><meta name=\"description\" content=\"Page metadata\"></head><body>page</body></html>"

def standalone() -> Html.Html:
  Html.Fragment{[Html.Text{"\n"}, Html.Trusted{"<!DOCTYPE HTML>"}, Html.page("Standalone", [Html.Text{"page"}])]}

def standalone_body() -> String:
  "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>Standalone</title></head><body>page</body></html>"

def body(response: Http.Response) -> String:
  Http.Response{_, _, content} = response
  content

def view_body(view: Html.Html) -> String:
  body(Controller.finish(~layout, Controller.render(view)))

def check_standalone() -> IO(Unit):
  +escaped = view_body(Html.Text{"<html>"})
  +siblings = view_body(Html.Fragment{[Html.Element{"html", [], []}, Html.Element{"section", [], []}]})
  do IO<Unit>:
    expect(String.eq(view_body(standalone()), standalone_body()))
    expect(String.contains(escaped, "<title>Default</title>") && String.contains(escaped, "<body>&lt;html&gt;</body>"))
    expect(String.contains(siblings, "<title>Default</title>") && String.contains(siblings, "<body><html></html><section></section></body>"))

def main() -> IO(Unit):
  do IO<Unit>:
    fragment : Http.Response <- request([Text.Field{"hx-request", "true"}])
    check(fragment, "text/html", "fragment")
    history : Http.Response <- request([Text.Field{"hx-request", "true"}, Text.Field{"hx-history-restore-request", "true"}])
    check(history, "text/html", document())
    json : Http.Response <- request([Text.Field{"accept", "application/json"}, Text.Field{"hx-request", "true"}])
    check(json, "application/json", "\"JSON page\"")
    replay : Http.Response <- request(RefreshStream.original_fields(Http.Request{"GET", "/_bwf/live", [], [Text.Field{"accept", "application/json"}], ""}))
    check(replay, "text/html", document())
    check_standalone()
    IO.print("PASS negotiation for HTML, fragments, history restore, JSON and Auto Refresh")
