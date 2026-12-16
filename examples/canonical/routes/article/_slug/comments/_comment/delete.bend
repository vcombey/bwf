import Base
import ../../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def action(context: Controller.SignedIn, slug: GenApi.ArticleSlug, comment: GenApi.CommentId) -> Action.Task<GenApi.DeleteCommentResponse>:
  Controller.SignedIn{_, author, _} = context
  do Action.Task:
    _ <- sql """
      DELETE FROM article_comments
      WHERE
        id = ${comment}
        AND author_id = ${author}
        AND article_id = (SELECT id FROM articles WHERE slug = ${slug})
      RETURNING id
    """
    return GenApi.DeleteComment204{}
