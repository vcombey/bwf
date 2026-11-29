import Base
import ./libs/http/Http.bend as Http
import ./src/Bwf/Controller.bend as Controller
import ./src/Bwf/Server.bend as Server
import ./examples/canonical/Application/Journal.openapi.yaml as Api
import ./examples/canonical/Web/RouteBindings.bend as Web

def serve(port: U32) -> IO(Unit):
  do IO<Unit>:
    db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    Server.serve_with_refresh(~Controller.Config, ~Web.app, ~Controller.database, Controller.Config{db, Api.path_account(), False{}}, "127.0.0.1", port)

def main() -> IO(Unit):
  serve(18088)
