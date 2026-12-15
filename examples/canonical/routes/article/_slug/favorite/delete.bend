import Base
import ../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Sql.bend as Sql

import ./post.bend as Favorite

def action(context: Controller.SignedIn, live: Bool, address: GenApi.ArticleSlug) -> IO(GenApi.FavoriteResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +slug = address
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  target = GenApi.encode_ArticleSlug(slug)
  -R = GenApi.FavoriteResponse
  Action.run(R, do Action.Task<R, R>:
    exists <- sql """
      WITH
        article AS (
          SELECT
            id
          FROM
            articles
          WHERE
            slug = ${target}
        ),
        changed AS (
          DELETE FROM article_favorites
          WHERE
            user_id = ${user}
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
    return Favorite.response(exists, live, slug))
