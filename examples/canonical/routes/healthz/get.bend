import Base
import ../../openapi.yaml as Api
import Bwf.Controller as Controller

def action(config: Controller.Config) -> IO(Api.HealthResponse):
  do IO<Api.HealthResponse>:
    return Api.Health200{"ok"}
