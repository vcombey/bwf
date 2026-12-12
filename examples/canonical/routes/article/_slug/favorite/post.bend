import Base
import ../../../../openapi.yaml as Api
import Bwf.Action as Action
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Sql as Sql

def response(exists: Bool, live: Bool, slug: Api.ArticleSlug) -> Api.FavoriteResponse:
  match exists live:
    case False{} _: Api.Favorite404{"Article not found"}
    case True{} True{}: Api.Favorite204{}
    case True{} False{}: Api.Favorite303{Contract.To{Api.target_article(slug)}}

def respond(live: Bool, slug: Api.ArticleSlug, query: IO(Sql.Outcome(Bool))) -> IO(Api.FavoriteResponse):
  -R = Api.FavoriteResponse
  attempt = Api.attempt_Favorite(Bool)
  Action.run(R, do Action.Task<R, R>:
    exists : Bool <- attempt(query)
    return response(exists, live, slug))

def action(context: Controller.SignedIn, live: Bool, address: Api.ArticleSlug) -> IO(Api.FavoriteResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +slug = address
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  target = Api.encode_ArticleSlug(slug)
  respond(live, slug, sql """
    WITH article AS (SELECT id FROM articles WHERE slug = ${target}),
    changed AS (
      INSERT INTO article_favorites (user_id, article_id) SELECT ${user}, id FROM article
      ON CONFLICT DO NOTHING
    )
    SELECT EXISTS (SELECT FROM article)
  """)
