import Base
import ../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Action.bend as Action
import bend-web-framework@0.1.0.0/Contract.bend as Contract
import bend-web-framework@0.1.0.0/Controller.bend as Controller
import bend-web-framework@0.1.0.0/Sql.bend as Sql

def response(exists: Bool, live: Bool, slug: GenApi.ArticleSlug) -> GenApi.FavoriteResponse:
  match exists live:
    case False{} _: GenApi.Favorite404{"Article not found"}
    case True{} True{}: GenApi.Favorite204{}
    case True{} False{}: GenApi.Favorite303{Contract.To{GenApi.target_article(slug)}}

def respond(live: Bool, slug: GenApi.ArticleSlug, query: IO(Sql.Outcome(Bool))) -> IO(GenApi.FavoriteResponse):
  -R = GenApi.FavoriteResponse
  attempt = GenApi.attempt_Favorite(Bool)
  Action.run(R, do Action.Task<R, R>:
    exists : Bool <- attempt(query)
    return response(exists, live, slug))

def action(context: Controller.SignedIn, live: Bool, address: GenApi.ArticleSlug) -> IO(GenApi.FavoriteResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +slug = address
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  target = GenApi.encode_ArticleSlug(slug)
  respond(live, slug, sql """
    WITH article AS (SELECT id FROM articles WHERE slug = ${target}),
    changed AS (
      INSERT INTO article_favorites (user_id, article_id) SELECT ${user}, id FROM article
      ON CONFLICT DO NOTHING
    )
    SELECT EXISTS (SELECT FROM article)
  """)
