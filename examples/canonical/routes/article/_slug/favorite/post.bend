import Base
import ../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Contract.bend as Contract
import bend-web-framework@0.1.1.0/Controller.bend as Controller

import ../../../../Model/Account/Identity.bend as Identity

def response(exists: Bool, live: Bool, slug: GenApi.ArticleSlug) -> GenApi.FavoriteResponse:
  match exists live:
    case False{} _: GenApi.Favorite404{}
    case True{} True{}: GenApi.Favorite204{}
    case True{} False{}: GenApi.Favorite303{Contract.To{GenApi.target_article(slug)}}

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
          INSERT INTO
            article_favorites (user_id, article_id)
          SELECT
            ${Identity.user_id(context)},
            id
          FROM
            article
          ON CONFLICT DO NOTHING
        )
      SELECT
        EXISTS (
          SELECT
          FROM
            article
        )
    """
    return response(exists, live, slug)
