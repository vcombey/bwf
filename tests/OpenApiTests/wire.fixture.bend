import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Route.bend as Route
import ../../../docs/examples/articles.openapi.yaml as Api

def decoded(path: Api.UpdateArticlePath, query: Api.UpdateArticleQuery, body: Api.UpdateArticleBody) -> String:
  Api.UpdateArticlePath{id} = path
  Api.UpdateArticleQuery{page, order} = query
  Api.UpdateArticleBody{title} = body
  Html.render(<button hx-post={url("/articles/{id}?{page}&{order}")}>{Api.encode_UpdateArticleBodyTitle(title)}</button>)

def values(raw: String) -> Result<&2, &2, String, String>:
  do Result<&2, &2, String, String>:
    +req : Http.Request <- Http.parse(raw)
    path : Api.UpdateArticlePath <- Route.match_path(Api.UpdateArticlePath, Api.route_updateArticle(), req)
    query : Api.UpdateArticleQuery <- Api.decode_UpdateArticleQuery(Http.request_query(req))
    fields : List<&2, Text.Field> <- Text.form(Http.request_body(req))
    body : Api.UpdateArticleBody <- Api.decode_UpdateArticleBody(fields)
    return decoded(path, query, body)

def report(result: Result<&2, &2, String, String>) -> String:
  match result:
    case Done{value}: value
    case Fail{message}: message

def main() -> String:
  report(values("POST /articles/mon-article?order=recent&page=2 HTTP/1.1\r\n\r\ntitle=A+B"))
