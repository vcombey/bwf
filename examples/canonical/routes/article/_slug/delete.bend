import Base
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import ../../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Accept.bend as Accept
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def deleted(format: Accept.Representation) -> Gen.DeleteArticleResponse<format>:
  match format:
    case Accept.Html{}: Gen.DeleteArticle303{Contract.To{url("/")}, Unit{}}
    case Accept.Json{}: Gen.DeleteArticle204{Unit{}}

def action(context: Controller.SignedIn, format: Accept.Representation, slug: Gen.ArticleSlug) -> Action.Task<Gen.DeleteArticleResponse<format>>:
  Controller.SignedIn{_, author, _} = context
  do Action.Task:
    _ <- sql """
      DELETE FROM articles
      WHERE slug = ${slug} AND author_id = ${author}
      RETURNING id
    """
    return deleted(format)
