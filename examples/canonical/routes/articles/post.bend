import Base
import ../../Gen/Api.bend as GenApi
import ../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.2.0/Accept.bend as Accept
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Form.bend as Form
import bend-web-framework@0.1.2.0/Html.bend as Html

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

def created(format: Accept.Representation, article: GenApi.PublishedArticle) -> GenApi.ArticlePublicationResponse:
  match format:
    case Accept.Json{}: GenApi.ArticlePublication201{article}
    case Accept.Html{}:
      GenApi.PublishedArticle{slug} = article
      GenApi.ArticlePublication303{Contract.To{GenApi.target_article(slug)}}

def action(context: Controller.SignedIn, format: Accept.Representation, input: GenApi.ArticleForm) -> Action.Task<GenApi.ArticlePublicationResponse>:
  Controller.SignedIn{_, author, _} = context
  GenApi.ArticleForm{+title, description, body, tags} = input
  do Action.Task:
    article <- sql as GenApi.PublishedArticle """
      INSERT INTO articles (slug, author_id, title, description, body, tags)
      VALUES
        (
          journal_slug(${title}),
          ${author},
          ${title},
          ${description},
          ${body},
          journal_tags(COALESCE(${tags}, ''))
        )
      RETURNING slug
    """
    return created(format, article)
