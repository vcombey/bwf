import Base
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../libs/json/Json.bend as Json

def document(result: Result<&2, &2, String, Json.Json>) -> Api.SpecResponse:
  match result:
    case Done{value}: Api.Spec200{value}
    case Fail{_}: Api.Spec500{"Request failed"}

def action(config: Controller.Config) -> IO(Api.SpecResponse):
  IO.pure(Api.SpecResponse, document(Json.parse(Api.document_json())))
