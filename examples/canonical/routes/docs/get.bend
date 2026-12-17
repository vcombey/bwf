import Base
import ../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/SwaggerUi.bend as SwaggerUi

def action(config: Controller.Config) -> IO(Gen.SwaggerResponse):
  view = SwaggerUi.view_with_methods(Gen.document_json(), ["GET"])
  do IO<Gen.SwaggerResponse>:
    return Gen.Swagger200{view}
