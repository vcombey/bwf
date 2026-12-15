import Base
import ./Gen/Routes.bend as GenRoutes

import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Server.bend as Server
import ./Env.bend as Env

def app(config: Controller.Config, request: Http.Request) -> IO(Http.Response):
  GenRoutes.dispatch(config, request)

def main() -> IO(Unit):
  do IO<Unit>:
    port : U32 <- Env.port("BWF_PORT", 18088)
    config : Controller.Config = Controller.Config{"", "/", False{}}
    Server.serve_with(~Controller.Config, ~app, config, "127.0.0.1", port)
