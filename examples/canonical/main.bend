import Base
import ./Gen/Api.bend as GenApi
import ./Gen/Routes.bend as GenRoutes
import ./Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Http.bend as Http
import bend-web-framework@0.1.1.0/I18n.bend as I18n
import bend-web-framework@0.1.1.0/Server.bend as Server
import bend-web-framework@0.1.1.0/Text.bend as Text
import bend-web-framework@0.1.1.0/Url.bend as Url

import ./Config.bend as Config

def localized(response: Http.Response) -> Http.Response:
  Http.Response{status, +headers, body} = response
  +kind = Text.value_or(Text.lookup(headers, "Content-Type"), "")
  Http.Response{status, Text.choose(List<&2, Text.Field>, String.starts_with(kind, "text/html"),
    Controller.response_header(Text.Field{"Vary", "Accept-Language"}, headers), headers), body}

def localized_app(config: Controller.Config, +request: Http.Request) -> IO(Http.Response):
  +locale = I18n.for_request(~GenMessages.Locale, ~GenMessages.locale_from_code, GenMessages.default_locale(), request)
  do IO<Http.Response>:
    response : Http.Response <- GenRoutes.dispatch_with_form_theme(~Config.field_error, locale, config, request)
    return localized(response)

def app(config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  localized_app(config, request)

def serve(port: U32) -> IO(Unit):
  do IO<Unit>:
    db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    Server.serve_with_refresh(~Controller.Config, ~app, ~Controller.database, Controller.Config{db, GenApi.path_account(), False{}}, "127.0.0.1", port)

def configured(port: Result<&2, &2, String, U32>) -> IO(Unit):
  match port:
    case Done{value}: serve(value)
    case Fail{message}: IO.die(Unit, 1, "BWF_PORT: " ++ message)

def start(port: Result<&1, &1, U32 & String, String>) -> IO(Unit):
  match port:
    case Done{value}: configured(Url.parse_u32(value))
    case Fail{_}: serve(18088)

def main() -> IO(Unit):
  do IO<Unit>:
    port : Result<&1, &1, U32 & String, String> <- IO.get_env("BWF_PORT")
    start(port)
