import Base
import ../../../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

import ../../../../Model/Article/Draft.bend as Draft

def validate(context: Controller.SignedIn, slug: Gen.ArticleSlug, input: Gen.CommentInput) -> IO(Gen.CommentValidation(Draft.CommentBusinessError)):
  Gen.fields_Comment(~Draft.CommentBusinessError, input, Draft.comment)

def action(context: Controller.SignedIn, slug: Gen.ArticleSlug, input: Gen.CommentForm) -> Action.Task<Gen.CommentResponse>:
  Controller.SignedIn{_, author, _} = context
  Gen.CommentForm{body} = input
  do Action.Task:
    _ <- sql """
      INSERT INTO article_comments (article_id, author_id, body)
      SELECT id, ${author}, ${body} FROM articles WHERE slug = ${slug}
      RETURNING id
    """
    return Gen.Comment204{}
