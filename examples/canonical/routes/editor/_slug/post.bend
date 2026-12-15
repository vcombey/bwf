import Base
import ../../../Gen/Api.bend as GenApi
import ../../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Form.bend as Form
import bend-web-framework@0.1.1.0/Html.bend as Html

import ../../../Model/Account/Identity.bend as Identity
import ../../../Model/Article/Draft.bend as Draft
import ../get.bend as Editor

def validate(context: Controller.SignedIn, slug: GenApi.ArticleSlug, input: GenApi.UpdateArticleInput) -> IO(GenApi.UpdateArticleValidation(Draft.BusinessError)):
  GenApi.fields_UpdateArticle(~Draft.BusinessError, input, Draft.title, Draft.description, Draft.body,
    Form.keep(~Maybe<&2, GenApi.ArticleFormTags>, ~Empty))

def editor(locale: GenMessages.Locale, slug: GenApi.ArticleSlug, form: GenApi.UpdateArticleView<Draft.BusinessError>) -> Html.Html:
  GenApi.UpdateArticleView{title, description, body, tags} = form
  Editor.page(locale, Some{slug}, title, description, body, tags)

def action(context: Controller.SignedIn, address: GenApi.ArticleSlug, input: GenApi.ArticleForm) -> Action.Task<GenApi.ArticleEditResponse>:
  GenApi.ArticleForm{title, description, body, tags} = input
  +slug = address
  do Action.Task:
    _ <- sql """
      UPDATE articles
      SET
        title = ${title},
        description = ${description},
        body = ${body},
        tags = journal_tags (COALESCE(${tags}, '')),
        updated_at = now()
      WHERE
        slug = ${slug}
        AND author_id = ${Identity.user_id(context)}
      RETURNING
        slug
    """
    return redirect(url("/article/{slug}"))
