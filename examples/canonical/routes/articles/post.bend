import Base
import ../../Gen/Types.bend as Gen
import ../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.2.0/Accept.bend as Accept
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Form.bend as Form
import bend-web-framework@0.1.2.0/Html.bend as Html

import ../../Model/Article/Draft.bend as Draft
import ../editor/get.bend as Editor

def validate(context: Controller.SignedIn, input: Gen.CreateArticleInput) -> IO(Gen.CreateArticleValidation(Draft.BusinessError)):
  Gen.fields_CreateArticle(~Draft.BusinessError, input, Draft.title, Draft.description, Draft.body,
    Form.keep(~Maybe<&2, Gen.ArticleFormTags>, ~Empty))

def message(issue: Gen.CreateArticleIssue<Draft.BusinessError>) -> GenMessages.Message:
  match issue:
    case Gen.CreateArticleTitleIssue{reason}: Editor.title_message(reason)
    case Gen.CreateArticleDescriptionIssue{reason}: Editor.description_message(reason)
    case Gen.CreateArticleBodyIssue{reason}: Editor.body_message(reason)
    case Gen.CreateArticleTagsIssue{reason}: Editor.tags_message(reason)

def editor(locale: GenMessages.Locale, form: Gen.CreateArticleView<Draft.BusinessError>) -> Html.Html:
  Gen.CreateArticleView{title, description, body, tags} = form
  Editor.page(locale, None{}, title, description, body, tags)

def created(format: Accept.Representation, article: Gen.PublishedArticle) -> Gen.ArticlePublicationResponse:
  match format:
    case Accept.Json{}: Gen.ArticlePublication201{article}
    case Accept.Html{}:
      Gen.PublishedArticle{slug} = article
      Gen.ArticlePublication303{Contract.To{url("/article/{slug}")}}

def action(context: Controller.SignedIn, format: Accept.Representation, input: Gen.ArticleForm) -> Action.Task<Gen.ArticlePublicationResponse>:
  Controller.SignedIn{_, author, _} = context
  Gen.ArticleForm{+title, description, body, tags} = input
  do Action.Task:
    article <- sql as Gen.PublishedArticle """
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
