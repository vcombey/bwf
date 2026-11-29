import Base
import ../../../../Application/Journal.openapi.yaml as Api
import ../../../../../../src/Bwf/Controller.bend as Controller
import ../../../Responses.bend as Responses

def action(context: Controller.SignedIn, live: Bool, slug: Api.ArticleSlug) -> IO(Api.FavoriteResponse):
  Controller.SignedIn{database, user, _} = context
  +address = slug
  target = Api.encode_ArticleSlug(address)
  do IO<Api.FavoriteResponse>:
    exists <- sql(database) """
      WITH article AS (SELECT id FROM articles WHERE slug = ${target}),
      changed AS (
        DELETE FROM article_favorites WHERE user_id = ${user} AND article_id = (SELECT id FROM article)
      )
      SELECT EXISTS (SELECT FROM article)
    """
    return Responses.favorite(exists, live, address)
