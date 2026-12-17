import Base
import ../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Controller.bend as Controller

def action(config: Controller.Config) -> IO(Gen.HealthResponse):
  do IO<Gen.HealthResponse>:
    return Gen.Health200{"ok"}
