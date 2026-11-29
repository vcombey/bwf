import Base
import ../../../Application/Journal.openapi.yaml as Api
import Bwf.Controller as Controller

def action(config: Controller.Config) -> IO(Api.HealthResponse):
  IO.pure(Api.HealthResponse, Api.Health200{"ok"})
