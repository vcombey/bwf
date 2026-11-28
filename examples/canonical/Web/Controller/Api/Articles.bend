import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../Application/Articles.bend as Articles

def list_response(result: Result<&2, &2, String, List<&2, Api.ArticleSummary>>) -> Api.ArticlesResponse:
  match result:
    case Fail{_}: Api.Articles500{"Request failed"}
    case Done{rows}: Api.Articles200{rows}

def action(config: Controller.Config) -> IO(Api.ArticlesResponse):
  do IO<Api.ArticlesResponse>:
    rows : Result<&2, &2, String, List<&2, Api.ArticleSummary>> <- Articles.list_articles(Controller.database(config))
    return list_response(rows)
