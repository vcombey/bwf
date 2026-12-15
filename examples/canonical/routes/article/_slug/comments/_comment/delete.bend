import Base
import ../../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Contract.bend as Contract
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Sql.bend as Sql

def comment_response(result: Sql.Integer, live: Bool, slug: GenApi.ArticleSlug) -> GenApi.DeleteCommentResponse:
  match result live:
    case Sql.Integer{"0"} _: GenApi.DeleteComment404{"Article or comment not found"}
    case _ True{}: GenApi.DeleteComment204{}
    case _ False{}: GenApi.DeleteComment303{Contract.To{GenApi.target_article(slug)}}

def action(context: Controller.SignedIn, live: Bool, slug: GenApi.ArticleSlug, comment: GenApi.DeleteCommentCommentSegment) -> IO(GenApi.DeleteCommentResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +address = slug
  target = GenApi.encode_ArticleSlug(address)
  id = GenApi.encode_DeleteCommentCommentSegment(comment)
  -R = GenApi.DeleteCommentResponse
  Action.run(R, do Action.Task<R, R>:
    result <- sql """
      DELETE FROM article_comments
      WHERE
        id::text = ${id}
        AND author_id = ${user}
        AND article_id = (
          SELECT
            id
          FROM
            articles
          WHERE
            slug = ${target}
        )
    """
    return comment_response(result, live, address))
