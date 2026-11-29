import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/SwaggerUi.bsx as SwaggerUi

def action(config: Controller.Config) -> IO(Api.SwaggerResponse):
  view = SwaggerUi.view_with_methods(Api.document_json(), ["GET"])
  IO.pure(Api.SwaggerResponse, Api.Swagger200{"API documentation", view})
