import Base
import ../../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Sql.bend as Sql

def comment_response(result: Sql.Integer, live: Bool, slug: GenApi.ArticleSlug) -> GenApi.DeleteCommentResponse:
  match result live:
    case Sql.Integer{"0"} _: GenApi.DeleteComment404{}
    case _ True{}: GenApi.DeleteComment204{}
    case _ False{}: GenApi.DeleteComment303{Contract.To{GenApi.target_article(slug)}}

def action(context: Controller.SignedIn, live: Bool, address: GenApi.ArticleSlug, comment: GenApi.DeleteCommentCommentSegment) -> Action.Task<GenApi.DeleteCommentResponse>:
  Controller.SignedIn{_, author, _} = context
  +slug = address
  do Action.Task:
    result <- sql """
      DELETE FROM article_comments
      WHERE
        id::text = ${comment}
        AND author_id = ${author}
        AND article_id = (SELECT id FROM articles WHERE slug = ${slug})
    """
    return comment_response(result, live, slug)
