import Base
import ../../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Sql as Sql

def favorite_response(result: Sql.Outcome(Bool), live: Bool, slug: Api.ArticleSlug) -> Api.FavoriteResponse:
  match result live:
    case Fail{_} _: Api.Favorite500{"Request failed"}
    case Done{False{}} _: Api.Favorite404{"Article not found"}
    case Done{True{}} True{}: Api.Favorite204{}
    case Done{True{}} False{}: Api.Favorite303{Contract.To{Api.target_article(slug)}}

def action(context: Controller.SignedIn, live: Bool, slug: Api.ArticleSlug) -> IO(Api.FavoriteResponse):
  Controller.SignedIn{database, raw_user, _} = context
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +address = slug
  target = Api.encode_ArticleSlug(address)
  do IO<Api.FavoriteResponse>:
    exists <- sql(database) """
      WITH article AS (SELECT id FROM articles WHERE slug = ${target}),
      changed AS (
        INSERT INTO article_favorites (user_id, article_id) SELECT ${user}, id FROM article
        ON CONFLICT DO NOTHING
      )
      SELECT EXISTS (SELECT FROM article)
    """
    return favorite_response(exists, live, address)
