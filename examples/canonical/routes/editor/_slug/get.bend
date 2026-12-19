import Base
import ../../../Gen/Types.bend as Gen
import ../../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text

import ../../../Model/Article/Draft.bend as Draft
import ../get.bend as Editor

def tag_names(tags: List<&2, Maybe<&2, Gen.ArticleTags>>) -> List<&2, String>:
  match tags:
    case Nil{}: []
    case None{} <> rest: tag_names(rest)
    case Some{Gen.ArticleTags{tag}} <> rest: tag <> tag_names(rest)

def defaults(article: Gen.Article) -> Gen.UpdateArticleValues:
  Gen.Article{_, _, Gen.ArticleTitle{title, _}, Gen.ArticleBody{body, _}, _, _, Gen.ArticleDescription{description, _}, tags, _} = article
  Gen.UpdateArticleValues{[title], [description], [body], [String.join(tag_names(tags), ",")]}

def page(locale: GenMessages.Locale, slug: Gen.ArticleSlug, form: Gen.UpdateArticleView<Draft.BusinessError>) -> Html.Html:
  Gen.UpdateArticleView{title, description, body, tags} = form
  Editor.document("Edit article",
    <form data-bwf-form-error="journal-form-error" method="post" action={url("/editor/{slug}")}>
      {Editor.fields(locale, title, description, body, tags)}
    </form>)

def action(locale: GenMessages.Locale, context: Controller.SignedIn, +slug: Gen.ArticleSlug, form: Gen.UpdateArticleView<Draft.BusinessError>) -> Action.Task<Gen.EditArticleResponse>:
  Controller.SignedIn{_, author, _} = context
  do Action.Task:
    article <- sql as Gen.Article """
      SELECT a.*
      FROM articles a
      WHERE a.slug = ${slug} AND a.author_id = ${author}
    """
    return Gen.EditArticle200{page(locale, slug, Gen.prefill_UpdateArticle(~Draft.BusinessError, form, defaults(article)))}
