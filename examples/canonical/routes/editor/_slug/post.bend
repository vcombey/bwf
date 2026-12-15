import Base
import ../../../Gen/Api.bend as GenApi
import ../../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Contract.bend as Contract
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Form.bend as Form
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Sql.bend as Sql

import ../../../Model/Article/Draft.bend as Draft
import ../get.bend as Editor

def validate(context: Controller.SignedIn, slug: GenApi.ArticleSlug, input: GenApi.UpdateArticleInput) -> IO(GenApi.UpdateArticleValidation(Draft.BusinessError)):
  GenApi.fields_UpdateArticle(~Draft.BusinessError, input, Draft.title, Draft.description, Draft.body,
    Form.keep(~Maybe<&2, GenApi.ArticleFormTags>, ~Empty))

def editor(locale: GenMessages.Locale, slug: GenApi.ArticleSlug, form: GenApi.UpdateArticleView<Draft.BusinessError>) -> Html.Html:
  GenApi.UpdateArticleView{title, description, body, tags} = form
  Editor.page(locale, Some{slug}, title, description, body, tags)

def action(context: Controller.SignedIn, target: GenApi.ArticleSlug, input: GenApi.ArticleForm) -> IO(GenApi.ArticleEditResponse):
  Controller.SignedIn{_, raw_user, _} = context
  GenApi.ArticleForm{headline, summary, markdown, topics} = input
  +author = {Sql.Id{raw_user} : Sql.Id<"users">}
  +title = GenApi.encode_ArticleFormTitle(headline)
  description = GenApi.encode_ArticleFormDescription(summary)
  body = GenApi.encode_ArticleFormBody(markdown)
  tags = Draft.tags(topics)
  +address = target
  slug = GenApi.encode_ArticleSlug(address)
  -R = GenApi.ArticleEditResponse
  Action.run(R, do Action.Task<R, R>:
    _ : String <- Action.require(R, String, sql """
      UPDATE articles
      SET
        title = ${title},
        description = ${description},
        body = ${body},
        tags = journal_tags (${tags}),
        updated_at = now()
      WHERE
        slug = ${slug}
        AND author_id = ${author}
      RETURNING
        slug
    """, GenApi.ArticleEdit404{"Article not found or not owned by you"}, GenApi.ArticleEdit500{"Request failed"})
    return GenApi.ArticleEdit303{Contract.To{GenApi.target_article(address)}})
