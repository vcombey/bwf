import Base
import ../../../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def action(context: Controller.SignedIn, slug: Gen.ArticleSlug) -> Action.Task<Gen.FavoriteResponse>:
  Controller.SignedIn{_, user, _} = context
  do Action.Task:
    _ <- sql """
      WITH
        article AS (SELECT id FROM articles WHERE slug = ${slug}),
        changed AS (
          INSERT INTO article_favorites (user_id, article_id)
          SELECT ${user}, id FROM article
          ON CONFLICT DO NOTHING
        )
      SELECT id FROM article
    """
    return Gen.Favorite204{}
