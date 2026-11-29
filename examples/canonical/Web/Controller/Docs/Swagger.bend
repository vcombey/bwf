import Base
import ../../../Application/Journal.openapi.yaml as Api
import Bwf.SwaggerUi as SwaggerUi

def action() -> IO(Api.SwaggerResponse):
  view = SwaggerUi.view_with_methods(Api.document_json(), ["GET"])
  do IO<Api.SwaggerResponse>:
    return Api.Swagger200{view}
