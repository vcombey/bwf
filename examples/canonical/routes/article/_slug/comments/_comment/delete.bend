import Base
import ../../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Contract.bend as Contract
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Sql.bend as Sql

import ../../../../../Model/Account/Identity.bend as Identity

def comment_response(result: Sql.Integer, live: Bool, slug: GenApi.ArticleSlug) -> GenApi.DeleteCommentResponse:
  match result live:
    case Sql.Integer{"0"} _: GenApi.DeleteComment404{}
    case _ True{}: GenApi.DeleteComment204{}
    case _ False{}: GenApi.DeleteComment303{Contract.To{GenApi.target_article(slug)}}

def action(context: Controller.SignedIn, live: Bool, address: GenApi.ArticleSlug, comment: GenApi.DeleteCommentCommentSegment) -> Action.Task<GenApi.DeleteCommentResponse>:
  +slug = address
  do Action.Task:
    result <- sql """
      DELETE FROM article_comments
      WHERE
        id::text = ${comment}
        AND author_id = ${Identity.user_id(context)}
        AND article_id = (
          SELECT
            id
          FROM
            articles
          WHERE
            slug = ${slug}
        )
    """
    return comment_response(result, live, slug)
