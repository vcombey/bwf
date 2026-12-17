import Base
import ../../../Gen/Types.bend as Gen
import ../../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Form.bend as Form

import ../get.bend as Editor

def tag_names(tags: List<&2, Maybe<&2, Gen.ArticleTags>>) -> List<&2, String>:
  match tags:
    case Nil{}: []
    case None{} <> rest: tag_names(rest)
    case Some{Gen.ArticleTags{tag}} <> rest: tag <> tag_names(rest)

def page(locale: GenMessages.Locale, article: Gen.Article) -> Gen.EditorPageResponse:
  Gen.Article{_, _, Gen.ArticleTitle{title, _}, Gen.ArticleBody{body, _}, _, slug, Gen.ArticleDescription{description, _}, tags, _} = article
  Gen.EditorPage200{Editor.page(locale, Some{slug},
    Form.Field{[title], Form.Unseen{}}, Form.Field{[description], Form.Unseen{}},
    Form.Field{[body], Form.Unseen{}}, Form.Field{[String.join(tag_names(tags), ",")], Form.Unseen{}})}

def action(locale: GenMessages.Locale, context: Controller.SignedIn, address: Gen.ArticleSlug) -> Action.Task<Gen.EditorPageResponse>:
  Controller.SignedIn{_, author, _} = context
  slug = address
  do Action.Task:
    article <- sql as Gen.Article """
      SELECT a.*
      FROM articles a
      WHERE a.slug = ${slug} AND a.author_id = ${author}
    """
    return page(locale, article)
