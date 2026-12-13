import Base
import ../../Gen/Api.bend as GenApi
import ../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.1.0/Accept.bend as Accept
import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Contract.bend as Contract
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Form.bend as Form
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Sql.bend as Sql

import ../../Model/Article/Draft.bend as Draft
import ../editor/get.bend as Editor

def validate(context: Controller.SignedIn, input: GenApi.CreateArticleInput) -> IO(GenApi.CreateArticleValidation(Draft.BusinessError)):
  GenApi.fields_CreateArticle(~Draft.BusinessError, input, Draft.title, Draft.description, Draft.body,
    Form.keep(~Maybe<&2, GenApi.ArticleFormTags>, ~Empty))

def message(issue: GenApi.CreateArticleIssue<Draft.BusinessError>) -> GenMessages.Message:
  match issue:
    case GenApi.CreateArticleTitleIssue{reason}: Editor.title_message(reason)
    case GenApi.CreateArticleDescriptionIssue{reason}: Editor.description_message(reason)
    case GenApi.CreateArticleBodyIssue{reason}: Editor.body_message(reason)
    case GenApi.CreateArticleTagsIssue{reason}: Editor.tags_message(reason)

def editor(locale: GenMessages.Locale, form: GenApi.CreateArticleView<Draft.BusinessError>) -> Html.Html:
  GenApi.CreateArticleView{title, description, body, tags} = form
  Editor.page(locale, None{}, title, description, body, tags)

def created(format: Accept.Representation, result: Sql.Outcome(GenApi.ArticleSlug)) -> GenApi.ArticlePublicationResponse:
  match format result:
    case Accept.Json{} Done{slug}: GenApi.ArticlePublication201{GenApi.PublishedArticle{GenApi.encode_ArticleSlug(slug)}}
    case Accept.Html{} Done{slug}: GenApi.ArticlePublication303{Contract.To{GenApi.target_article(slug)}}
    case _ Fail{_}: GenApi.ArticlePublication500{"Request failed"}

def article_saved(format: Accept.Representation, result: Maybe<&2, String>) -> GenApi.ArticlePublicationResponse:
  match result:
    case Some{slug}: created(format, GenApi.make_ArticleSlug(slug))
    case None{}: GenApi.ArticlePublication500{"Article insert did not return a slug"}

def action(context: Controller.SignedIn, format: Accept.Representation, input: GenApi.ArticleForm) -> IO(GenApi.ArticlePublicationResponse):
  Controller.SignedIn{_, raw_user, _} = context
  GenApi.ArticleForm{headline, summary, markdown, topics} = input
  +author = {Sql.Id{raw_user} : Sql.Id<"users">}
  +title = GenApi.encode_ArticleFormTitle(headline)
  description = GenApi.encode_ArticleFormDescription(summary)
  body = GenApi.encode_ArticleFormBody(markdown)
  tags = Draft.tags(topics)
  -R = GenApi.ArticlePublicationResponse
  -Saved = Maybe<&2, String>
  attempt = GenApi.attempt_ArticlePublication(Saved)
  Action.run(R, do Action.Task<R, R>:
    saved : Saved <- attempt(sql """
      INSERT INTO articles (slug, author_id, title, description, body, tags)
      VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(${tags}))
      RETURNING slug
    """)
    return article_saved(format, saved))
