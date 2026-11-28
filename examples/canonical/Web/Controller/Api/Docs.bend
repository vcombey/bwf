import Base
import ../../../../../libs/schema/Schema.bend as Schema
import ../../../../../libs/openapi/OpenApi.bend as OpenApi
import ../../../../../src/Bwf/Route.bend as Route
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../Routes.bend as Routes

def action(config: Controller.Config, params: Unit) -> IO(Controller.Response):
  schema = Schema.array(Schema.object([("id", Schema.text()), ("title", Schema.text()), ("body", Schema.text()), ("author_id", Schema.text())], ["id", "title", "body", "author_id"]))
  endpoint = OpenApi.endpoint(Route.method_of(Unit, Routes.api_articles()), Route.pattern_of(Unit, Routes.api_articles()), "List articles", schema)
  IO.pure(Controller.Response, Controller.json(OpenApi.document("Bwf Journal", "0.1.0", [endpoint])))
