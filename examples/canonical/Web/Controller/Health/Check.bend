import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Controller.bend as Controller

def action(config: Controller.Config) -> IO(Api.HealthResponse):
  IO.pure(Api.HealthResponse, Api.Health200{"ok"})
