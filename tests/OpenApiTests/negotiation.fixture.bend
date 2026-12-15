import Base
import ./negotiation.json as Api
import bend-web-framework@0.1.1.0/Router.bend as Router
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Accept.bend as Accept
import bend-web-framework@0.1.1.0/Http.bend as Http
import bend-web-framework@0.1.1.0/Text.bend as Text
import bend-web-framework@0.1.1.0/Sql.bend as Sql
import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/RefreshStream.bend as RefreshStream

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

def preview(config: Controller.Config, format: Accept.Representation, fragment: Bool, id: Api.PreviewIdSegment) -> IO(Api.PreviewResponse<format>):
  do IO<Api.PreviewResponse<format>>:
    return preview_body(format, fragment, Api.Preview200Headers{Api.Preview200HeadersVaryValue{"Origin, accept", Unit{}}})

def request(fields: List<&2, Text.Field>) -> IO(Http.Response):
  do IO<Http.Response>:
    response : Controller.Response <- Api.run_preview(preview, Controller.Config{"", "/login", False{}}, Api.PreviewPath{Api.PreviewIdSegment{"42", Unit{}}},
      Http.Request{"GET", "/preview/42", [], fields, ""})
    return Controller.finish(~layout, response)

def replay(parsed: Result<&2, &2, String, Http.Request>) -> IO(Http.Response):
  match parsed:
    case Done{original}: request(Http.request_headers(original))
    case Fail{error}: IO.die(Http.Response, 1, error)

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
    && String.eq(vary, "Accept, HX-Request, HX-History-Restore-Request, HX-Boosted, HX-Target, Origin"))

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

def optional(result: Sql.Outcome(Maybe<&2, String>)) -> IO(Sql.Outcome(Maybe<&2, String>)):
  do IO<Sql.Outcome(Maybe<&2, String>)>:
    return result

def reply(value: Api.PreviewResponse<Accept.Json{}>) -> IO(Http.Response):
  do IO<Http.Response>:
    response : Controller.Response <- Api.render_PreviewResponse(Accept.Json{}, value)
    return Controller.finish(~layout, response)

def required(result: Sql.Outcome(Maybe<&2, String>)) -> IO(Http.Response):
  do IO<Http.Response>:
    value : Api.PreviewResponse<Accept.Json{}> <- Action.run(Api.PreviewResponse<Accept.Json{}>,
      do Action.Task<Api.PreviewResponse<Accept.Json{}>, Api.PreviewResponse<Accept.Json{}>>:
        text : String <- Api.require_Preview(Accept.Json{}, String, optional(result))
        return Api.Preview200{text, Api.Preview200Headers{Api.Preview200HeadersVaryValue{"Origin", Unit{}}}})
    reply(value)

def can_be_missing() -> IO(Http.Response):
  do IO<Http.Response>:
    value : Api.PreviewResponse<Accept.Json{}> <- Action.run(Api.PreviewResponse<Accept.Json{}>,
      do Action.Task<Api.PreviewResponse<Accept.Json{}>, Api.PreviewResponse<Accept.Json{}>>:
        text : Maybe<&2, String> <- Api.attempt_Preview(Accept.Json{}, Maybe<&2, String>, optional(Done{None{}}))
        return Api.Preview200{Text.value_or(text, "optional"), Api.Preview200Headers{Api.Preview200HeadersVaryValue{"Origin", Unit{}}}})
    reply(value)

def check_error(response: Http.Response, code: U32, expected: String) -> IO(Unit):
  Http.Response{status, _, text} = response
  expect(U32.is_eq(status, code) && String.eq(text, expected))

def check_actions() -> IO(Unit):
  do IO<Unit>:
    present : Http.Response <- required(Done{Some{"found"}})
    check_error(present, 200, "\"found\"")
    missing : Http.Response <- required(Done{None{}})
    check_error(missing, 404, "Not found")
    failed : Http.Response <- required(Fail{"simulated query failure"})
    check_error(failed, 500, "Request failed")
    skipped : Http.Response <- can_be_missing()
    check_error(skipped, 200, "\"optional\"")

def handler(+locale: String, op: Api.Operation) -> Api.Handler(op):
  match op:
    case Api.OnPreview{}: preview

def wrap(+locale: String, pattern: String, ctx: Maybe<&2, Controller.Context>, wire: Http.Request, call: IO(Controller.Response)) -> IO(Controller.Response):
  match ctx:
    case None{}:
      do IO<Controller.Response>:
        response : Controller.Response <- call
        return Controller.with_header(Text.Field{"X-Page", locale ++ pattern ++ " " ++ Http.request_path(wire)}, response)
    case Some{_}: IO.die(Controller.Response, 1, "Unexpected session on a public route")

def mounted(response: Http.Response) -> Bool:
  Http.Response{_, headers, _} = response
  String.eq(Text.value_or(Text.lookup(headers, "X-Page"), ""), "fr/preview/:id /preview/42")

def check_mount() -> IO(Unit):
  do IO<Unit>:
    +result : Http.Response <- Router.dispatch(~layout, Api.mount_pages_with(~String, ~handler, ~wrap, "fr"),
      Controller.Config{"", "/login", False{}}, Http.Request{"GET", "/preview/42", [], [], ""})
    check(result, "text/html", document())
    expect(mounted(result))

def main() -> IO(Unit):
  do IO<Unit>:
    check_mount()
    fragment : Http.Response <- request([Text.Field{"hx-request", "true"}])
    check(fragment, "text/html", "fragment")
    boosted : Http.Response <- request([Text.Field{"hx-request", "true"}, Text.Field{"hx-boosted", "true"}])
    check(boosted, "text/html", document())
    targeted : Http.Response <- request([Text.Field{"hx-request", "true"}, Text.Field{"hx-boosted", "true"}, Text.Field{"hx-target", "preview"}])
    check(targeted, "text/html", "fragment")
    history : Http.Response <- request([Text.Field{"hx-request", "true"}, Text.Field{"hx-history-restore-request", "true"}])
    check(history, "text/html", document())
    json : Http.Response <- request([Text.Field{"accept", "application/json"}, Text.Field{"hx-request", "true"}])
    check(json, "application/json", "\"JSON page\"")
    wire : String = RefreshStream.stored_request(Http.Request{"GET", "/preview/42", [],
      [Text.Field{"hx-request", "true"}, Text.Field{"hx-boosted", "true"}], ""})
    live : Http.Response <- replay(Http.parse(wire))
    check(live, "text/html", document())
    check_standalone()
    check_actions()
    IO.print("PASS negotiation for HTML, fragments, history restore, JSON and Auto Refresh")
