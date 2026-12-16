import Base
import ../../../Gen/Api.bend as GenApi
import ../../../Gen/Db.bend as GenDb
import ../../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Form.bend as Form

import ../get.bend as Editor

def tag_names(tags: List<&2, Maybe<&2, String>>) -> List<&2, String>:
  match tags:
    case Nil{}: []
    case None{} <> rest: tag_names(rest)
    case Some{tag} <> rest: tag <> tag_names(rest)

def action(locale: GenMessages.Locale, context: Controller.SignedIn, address: GenApi.ArticleSlug) -> Action.Task<GenApi.EditorPageResponse>:
  Controller.SignedIn{_, author, _} = context
  +slug = address
  do Action.Task:
    +article <- sql as GenDb.Article """
      SELECT a.*
      FROM articles a
      WHERE a.slug = ${slug} AND a.author_id = ${author}
    """
    tags : String = String.join(tag_names(GenDb.Article.tags(article)), ",")
    return GenApi.EditorPage200{Editor.page(locale, Some{slug},
      Form.Field{[GenDb.Article.title(article)], Form.Unseen{}}, Form.Field{[GenDb.Article.description(article)], Form.Unseen{}},
      Form.Field{[GenDb.Article.body(article)], Form.Unseen{}}, Form.Field{[tags], Form.Unseen{}})}
