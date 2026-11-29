import Base
import ../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Sql as Sql

def deleted(result: Result<&2, &2, String, Maybe<&2, Sql.Id<"articles">>>) -> Api.ArticleWriteResponse:
  match result:
    case Fail{_}: Api.ArticleWrite500{"Request failed"}
    case Done{Some{_}}: Api.ArticleWrite303{Contract.To{Api.target_home(None{}, None{}, None{})}}
    case Done{None{}}: Api.ArticleWrite404{"Article not found or not owned by you"}

def action(context: Controller.SignedIn, slug: Api.ArticleSlug) -> IO(Api.ArticleWriteResponse):
  Controller.SignedIn{database, raw_user, _} = context
  +author = {Sql.Id{raw_user} : Sql.Id<"users">}
  id = Api.encode_ArticleSlug(slug)
  do IO<Api.ArticleWriteResponse>:
    result <- sql(database) """
      DELETE FROM articles
      WHERE slug = ${id} AND author_id = ${author}
      RETURNING id
    """
    return deleted(result)
