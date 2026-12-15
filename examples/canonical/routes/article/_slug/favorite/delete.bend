import Base
import ../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Controller.bend as Controller

import ../../../../Model/Account/Identity.bend as Identity
import ./post.bend as Favorite

def action(context: Controller.SignedIn, live: Bool, address: GenApi.ArticleSlug) -> Action.Task<GenApi.FavoriteResponse>:
  +slug = address
  do Action.Task:
    exists <- sql """
      WITH
        article AS (
          SELECT
            id
          FROM
            articles
          WHERE
            slug = ${slug}
        ),
        changed AS (
          DELETE FROM article_favorites
          WHERE
            user_id = ${Identity.user_id(context)}
            AND article_id = (
              SELECT
                id
              FROM
                article
            )
        )
      SELECT
        EXISTS (
          SELECT
          FROM
            article
        )
    """
    return Favorite.response(exists, live, slug)
