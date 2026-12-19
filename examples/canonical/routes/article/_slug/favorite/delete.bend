import Base
import ../../../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def action(context: Controller.SignedIn, slug: Gen.ArticleSlug) -> Action.Task<Gen.UnfavoriteResponse>:
  Controller.SignedIn{_, user, _} = context
  do Action.Task:
    _ <- sql """
      WITH
        article AS (SELECT id FROM articles WHERE slug = ${slug}),
        changed AS (
          DELETE FROM article_favorites
          WHERE user_id = ${user} AND article_id = (SELECT id FROM article)
        )
      SELECT id FROM article
    """
    return Gen.Unfavorite204{}
