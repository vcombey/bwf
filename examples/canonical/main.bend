import Base
import Bwf.Alert as Alert
import Bwf.AutoRefresh as AutoRefresh
import Bwf.Controller as Controller
import Bwf.ErrorPage as ErrorPage
import Bwf.Html as Html
import Bwf.Htmx as Htmx
import Bwf.Http as Http
import Bwf.I18n as I18n
import Bwf.Router as Router
import Bwf.Server as Server
import Bwf.Static as Static
import Bwf.Text as Text
import Bwf.Url as Url
import ./openapi.yaml as Api
import ./routes as Routes
import ./messages.mf2.json as Messages
import ./Config.bend as Config

def default_layout(+locale: Messages.Locale, body: Html.Html) -> Html.Html:
  <html lang="en" hx-boost="true">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      <title>Bwf / Journal</title>
      <link rel="stylesheet" href={Static.asset_path("app.css")} />
      {Htmx.assets()}
      {AutoRefresh.assets()}
      {Html.script_module(Static.asset_path("ui-sdk/web.js"))}
      {Html.script_module(Static.asset_path("journal.mjs"))}
    </head>
    <body class="mx-auto max-w-5xl bg-(--ui-background) px-4 pb-12 text-(--ui-foreground)" hx-history="false">
      <template id="journal-form-error">
        {Alert.render(Alert.Error{"Request failed. Try again."}, [Text.Field{"data-slot", "field-error"}, Text.Field{"class", "mt-2"}])}
      </template>
      <nav lang={Messages.locale_code(locale)} aria-label={Messages.main_navigation(locale)} class="flex flex-wrap items-center justify-between gap-3 py-4">
        <a class="text-xl font-semibold" href={url("/")}>Journal</a>
        <div class="flex flex-wrap gap-2">
          <ui-button><a data-slot="button" href={url("/settings")}>{Messages.settings(locale)}</a></ui-button>
          <ui-button><a data-slot="button" href={url("/login")}>{Messages.sign_in(locale)}</a></ui-button>
          <ui-button><a data-slot="button" href={url("/register")}>{Messages.register(locale)}</a></ui-button>
          <ui-button><a data-slot="button" data-variant="solid" href={url("/editor")}>{Messages.write_article(locale)}</a></ui-button>
        </div>
      </nav>
      <ui-separator data-slot="separator" class="block"></ui-separator>
      <main class="grid gap-6 py-6">{body}</main>
    </body>
  </html>

def not_found() -> Html.Html:
  <>
    <head><title>Page not found · Journal</title></head>
    <section class="grid gap-3">
      <h1 class="text-3xl font-semibold">Page not found</h1>
      <a href={url("/")}>Back to the Journal</a>
    </section>
  </>

def unavailable() -> Html.Html:
  <html lang="en" hx-boost="true">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      {Htmx.assets()}
      <title>Journal unavailable</title>
    </head>
    <body>
      <main>
        <h1 class="text-3xl font-semibold">The Journal is temporarily unavailable</h1>
        <p>Try again in a moment.</p>
        <a href={url("/")}>Back to the Journal</a>
      </main>
    </body>
  </html>

def error_views() -> ErrorPage.Views:
  ErrorPage.Views{Some{not_found()}, Some{unavailable()}}

def localized(response: Http.Response) -> Http.Response:
  Http.Response{status, +headers, body} = response
  +kind = Text.value_or(Text.lookup(headers, "Content-Type"), "")
  Http.Response{status, Text.choose(List<&2, Text.Field>, String.starts_with(kind, "text/html"),
    Controller.response_header(Text.Field{"Vary", "Accept-Language"}, headers), headers), body}

def localized_app(config: Controller.Config, +request: Http.Request) -> IO(Http.Response):
  +language = Text.value_or(Http.header(request, "Accept-Language"), "")
  +locale = I18n.preferred(~Messages.Locale, ~Messages.locale_from_code, Messages.default_locale(), language)
  do IO<Http.Response>:
    response : Http.Response <- Router.dispatch_with_form_theme(~Config.field_error, body => default_layout(locale, body),
      error_views(), Routes.endpoints(), config, request)
    return localized(response)

def app(config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  localized_app(config, request)

def serve(port: U32) -> IO(Unit):
  do IO<Unit>:
    db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    Server.serve_with_refresh(~Controller.Config, ~app, ~Controller.database, Controller.Config{db, Api.path_account(), False{}}, "127.0.0.1", port)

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
