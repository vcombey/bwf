import Base
import ../../openapi.yaml as Api
import Bwf.Controller as Controller
import Bwf.SwaggerUi as SwaggerUi

def action(config: Controller.Config) -> IO(Api.SwaggerResponse):
  view = SwaggerUi.view_with_methods(Api.document_json(), ["GET"])
  do IO<Api.SwaggerResponse>:
    return Api.Swagger200{view}
