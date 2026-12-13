import Base
import ./Gen/Routes.bend as GenRoutes

import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Htmx.bend as Htmx
import bend-web-framework@0.1.1.0/Http.bend as Http
import bend-web-framework@0.1.1.0/Router.bend as Router
import bend-web-framework@0.1.1.0/Server.bend as Server
import bend-web-framework@0.1.1.0/Static.bend as Static
import bend-web-framework@0.1.1.0/Text.bend as Text
import bend-web-framework@0.1.1.0/Url.bend as Url

def layout(body: Html.Html) -> Html.Html:
  <html lang="en" hx-boost="true">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      {@Htmx.assets()}
      <title>__BWF_PROJECT_NAME__</title>
      <link rel="stylesheet" href={Static.asset_path("site.css")} />
    </head>
    <body><main>{body}</main></body>
  </html>

def app(config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  Router.dispatch(~layout, GenRoutes.endpoints(), config, request)

def serve(port: U32) -> IO(Unit):
  Server.serve_with(~Controller.Config, ~app, Controller.Config{"", "/", False{}}, "127.0.0.1", port)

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
