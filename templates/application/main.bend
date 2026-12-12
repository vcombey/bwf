import Base
import Bwf.Controller as Controller
import Bwf.Html as Html
import Bwf.Htmx as Htmx
import Bwf.Http as Http
import Bwf.Router as Router
import Bwf.Server as Server
import Bwf.Static as Static
import Bwf.Text as Text
import Bwf.Url as Url
import ./routes as Routes

def layout(body: Html.Html) -> Html.Html:
  <html lang="en" hx-boost="true">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      {Htmx.assets()}
      <title>__BWF_PROJECT_NAME__</title>
      <link rel="stylesheet" href={Static.asset_path("site.css")} />
    </head>
    <body><main>{body}</main></body>
  </html>

def app(config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  Router.dispatch(~layout, Routes.endpoints(), config, request)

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
