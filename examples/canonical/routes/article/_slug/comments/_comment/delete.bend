import Base
import ../../../../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def action(context: Controller.SignedIn, slug: Gen.ArticleSlug, comment: Gen.ArticleCommentId) -> Action.Task<Gen.DeleteCommentResponse>:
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
    return Gen.DeleteComment204{}
