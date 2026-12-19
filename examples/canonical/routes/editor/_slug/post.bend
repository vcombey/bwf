import Base
import ../../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Form.bend as Form

import ../../../Model/Article/Draft.bend as Draft

def validate(context: Controller.SignedIn, slug: Gen.ArticleSlug, input: Gen.UpdateArticleInput) -> IO(Gen.UpdateArticleValidation(Draft.BusinessError)):
  Gen.fields_UpdateArticle(~Draft.BusinessError, input, Draft.title, Draft.description, Draft.body,
    Form.keep(~Maybe<&2, Gen.ArticleFormTags>, ~Empty))

def action(context: Controller.SignedIn, address: Gen.ArticleSlug, input: Gen.ArticleForm) -> Action.Task<Gen.UpdateArticleResponse>:
  Controller.SignedIn{_, author, _} = context
  Gen.ArticleForm{title, description, body, tags} = input
  +slug = address
  do Action.Task:
    _ <- sql """
      UPDATE articles
      SET
        title = ${title},
        description = ${description},
        body = ${body},
        tags = journal_tags(COALESCE(${tags}, '')),
        updated_at = now()
      WHERE slug = ${slug} AND author_id = ${author}
      RETURNING slug
    """
    return redirect(url("/article/{slug}"))
