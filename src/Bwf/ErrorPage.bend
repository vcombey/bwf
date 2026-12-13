import Base
import ../../libs/html/Html.bend as Html
import ../../libs/http/Accept.bend as Accept
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

type Error is Data:
  NotFound{}
  Internal{}

type Views is Data:
  Views{not_found: Maybe<&2, Html.Html>, internal: Maybe<&2, Html.Html>}

def defaults() -> Views:
  Views{None{}, None{}}

def status(error: Error) -> U32:
  match error:
    case NotFound{}: 404
    case Internal{}: 500

def message(error: Error) -> String:
  match error:
    case NotFound{}: "Not found"
    case Internal{}: "Request failed"

def view_or_default(custom: Maybe<&2, Html.Html>, +title: String) -> Html.Html:
  match custom:
    case Some{custom_html}: custom_html
    case None{}: Html.page(title, [Html.Element{"h1", [], [Html.BwfTextNode{title}]}])

def view(views: Views, error: Error) -> Html.Html:
  Views{not_found, internal} = views
  match error:
    case NotFound{}: view_or_default(not_found, "Page not found")
    case Internal{}: view_or_default(internal, "Something went wrong")

def json(+error: Error) -> Http.Response:
  +code = status(error)
  Http.json(code, "{\"statusCode\":" ++ U32.show(code) ++ ",\"message\":" ++ Json.quote(message(error)) ++ "}")

def otherwise(plain: Bool, +error: Error) -> Http.Response:
  match plain:
    case True{}: Http.text(status(error), message(error))
    case False{}: Http.Response{status(error), [], ""}

def render(choice: Maybe<&2, Accept.Representation>, +error: Error, views: Views, fields: List<&2, Text.Field>, html: Error -> Html.Html -> Http.Response) -> Http.Response:
  match choice:
    case Some{Accept.Html{}}: html(error, view(views, error))
    case Some{Accept.Json{}}: json(error)
    case None{}: otherwise(Accept.allows_plain(fields), error)
