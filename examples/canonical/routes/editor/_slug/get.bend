import Base
import ../../../Gen/Api.bend as GenApi
import ../../../Gen/Db.bend as GenDb
import ../../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Form.bend as Form
import bend-web-framework@0.1.1.0/Sql.bend as Sql

import ../get.bend as Editor

def tag_names(tags: List<&2, Maybe<&2, String>>) -> List<&2, String>:
  match tags:
    case Nil{}: []
    case None{} <> rest: tag_names(rest)
    case Some{tag} <> rest: tag <> tag_names(rest)

def action(locale: GenMessages.Locale, context: Controller.SignedIn, address: GenApi.ArticleSlug) -> IO(GenApi.EditorPageResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +slug = address
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +key = GenApi.encode_ArticleSlug(slug)
  query = sql as GenDb.Article """
    SELECT
      a.*
    FROM
      articles a
    WHERE
      a.author_id = ${user}
      AND a.id = (
        SELECT
          id
        FROM
          articles
        WHERE
          slug = ${key}
          OR legacy_id = ${key}
          OR id = CASE
            WHEN ${key}::text ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' THEN ${key}::text::uuid
          END
        ORDER BY
          (slug = ${key}) DESC
        LIMIT
          1
      )
    LIMIT
      1
  """
  -R = GenApi.EditorPageResponse
  Action.run(R, do Action.Task<R, R>:
    +article : GenDb.Article <- Action.require(R, GenDb.Article, query,
      GenApi.EditorPage404{"Article not found or not owned by you"}, GenApi.EditorPage500{"Request failed"})
    tags : String = String.join(tag_names(GenDb.Article.tags(article)), ",")
    return GenApi.EditorPage200{Editor.page(locale, Some{slug},
      Form.Field{[GenDb.Article.title(article)], Form.Unseen{}}, Form.Field{[GenDb.Article.description(article)], Form.Unseen{}},
      Form.Field{[GenDb.Article.body(article)], Form.Unseen{}}, Form.Field{[tags], Form.Unseen{}})})
