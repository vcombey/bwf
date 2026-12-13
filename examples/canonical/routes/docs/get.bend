import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/SwaggerUi.bend as SwaggerUi

def action(config: Controller.Config) -> IO(GenApi.SwaggerResponse):
  view = SwaggerUi.view_with_methods(GenApi.document_json(), ["GET"])
  do IO<GenApi.SwaggerResponse>:
    return GenApi.Swagger200{view}
