import Base
import ../../../../../libs/json/Json.bend as Json
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../Application/Articles.bend as Articles

def article_json(row: Articles.ArticleSummary) -> Json.Json:
  Articles.ArticleSummary{id, title, body, author} = row
  Json.Obj{[("id", Json.Str{id}), ("title", Json.Str{title}), ("body", Json.Str{body}), ("author_id", Json.Str{author})]}

def articles_json(rows: List<&2, Articles.ArticleSummary>) -> List<&2, Json.Json>:
  match rows:
    case Nil{}: []
    case row <> rest: article_json(row) <> articles_json(rest)

def list_response(result: Result<&2, &2, String, List<&2, Articles.ArticleSummary>>) -> Controller.Response:
  match result:
    case Fail{_}: Controller.server_error()
    case Done{rows}: Controller.json(Json.Arr{articles_json(rows)})

def action(config: Controller.Config, params: Unit) -> IO(Controller.Response):
  do IO<Controller.Response>:
    rows : Result<&2, &2, String, List<&2, Articles.ArticleSummary>> <- Articles.list_articles(Controller.database(config))
    return list_response(rows)
