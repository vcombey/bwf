import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Controller.bend as Controller

def action(config: Controller.Config) -> IO(GenApi.HealthResponse):
  do IO<GenApi.HealthResponse>:
    return GenApi.Health200{"ok"}
