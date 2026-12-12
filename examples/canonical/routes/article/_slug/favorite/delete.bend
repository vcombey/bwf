import Base
import ../../../../openapi.yaml as Api
import ./post.bend as Favorite
import Bwf.Controller as Controller
import Bwf.Sql as Sql

def action(context: Controller.SignedIn, live: Bool, address: Api.ArticleSlug) -> IO(Api.FavoriteResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +slug = address
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  target = Api.encode_ArticleSlug(slug)
  Favorite.respond(live, slug, sql """
    WITH article AS (SELECT id FROM articles WHERE slug = ${target}),
    changed AS (
      DELETE FROM article_favorites WHERE user_id = ${user} AND article_id = (SELECT id FROM article)
    )
    SELECT EXISTS (SELECT FROM article)
  """)
