import Base
import ./libs/http/Http.bend as Http
import ./src/Bwf/Controller.bend as Controller
import ./src/Bwf/Server.bend as Server
import ./examples/canonical/Web/Routes.bend as Routes
import ./examples/canonical/Web/RouteBindings.bend as Web

def main() -> IO(Unit):
  do IO<Unit>:
    db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    Server.serve_with(~Controller.Config, ~Web.app, Controller.Config{db, Routes.path(Routes.account()), False{}}, "127.0.0.1", 18088)
