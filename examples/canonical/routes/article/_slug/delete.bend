import Base
import ../../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Sql as Sql

def deleted(result: Result<&2, &2, String, Maybe<&2, Sql.Id<"articles">>>) -> Api.ArticleWriteResponse:
  match result:
    case Fail{_}: Api.ArticleWrite500{"Request failed"}
    case Done{Some{_}}: Api.ArticleWrite303{Contract.To{Api.target_home(None{}, None{}, None{})}}
    case Done{None{}}: Api.ArticleWrite404{"Article not found or not owned by you"}

def by_address(context: Controller.SignedIn, id: String) -> IO(Api.ArticleWriteResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +author = {Sql.Id{raw_user} : Sql.Id<"users">}
  do IO<Api.ArticleWriteResponse>:
    result <- sql """
      DELETE FROM articles
      WHERE slug = ${id} AND author_id = ${author}
      RETURNING id
    """
    return deleted(result)

def action(context: Controller.SignedIn, slug: Api.ArticleSlug) -> IO(Api.ArticleWriteResponse):
  by_address(context, Api.encode_ArticleSlug(slug))
