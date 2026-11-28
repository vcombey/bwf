import Base
import ../../../../../src/Bwf/Controller.bend as Controller

def action(config: Controller.Config, params: Unit) -> IO(Controller.Response):
  IO.pure(Controller.Response, Controller.text(200, "ok"))
