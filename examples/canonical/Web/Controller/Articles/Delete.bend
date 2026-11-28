import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../src/Bwf/Controller.bend as Controller

def deleted(result: Result<&2, &2, String, Maybe<&2, String>>) -> Api.ArticleWriteResponse:
  match result:
    case Fail{_}: Api.ArticleWrite500{"Request failed"}
    case Done{Some{_}}: Api.ArticleWrite303{Contract.To{Api.target_home(None{}, None{}, None{})}}
    case Done{None{}}: Api.ArticleWrite404{"Article not found or not owned by you"}

def action(context: Controller.SignedIn, slug: Api.ArticleSlug) -> IO(Api.ArticleWriteResponse):
  Controller.SignedIn{database, author, _} = context
  id = Api.encode_ArticleSlug(slug)
  do IO<Api.ArticleWriteResponse>:
    result <- sql(database) """
      DELETE FROM articles
      WHERE slug = ${id} AND author_id = ${author}
      RETURNING id
    """
    return deleted(result)
