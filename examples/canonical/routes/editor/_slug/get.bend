import Base
import Bwf.Action as Action
import Bwf.Db as Db
import ../../../openapi.yaml as Api
import Bwf.Sql as Sql
import Bwf.Controller as Controller
import ../get.bend as Editor

def tag_names(tags: List<&2, Maybe<&2, String>>) -> List<&2, String>:
  match tags:
    case Nil{}: []
    case None{} <> rest: tag_names(rest)
    case Some{tag} <> rest: tag <> tag_names(rest)

def action(context: Controller.SignedIn, address: Api.ArticleSlug) -> IO(Api.EditorPageResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +slug = address
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +key = Api.encode_ArticleSlug(slug)
  query = sql as Db.Article """
    SELECT a.* FROM articles a
    WHERE a.author_id = ${user} AND a.id = (
      SELECT id FROM articles WHERE slug = ${key} OR legacy_id = ${key}
         OR id = CASE WHEN ${key}::text ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
                      THEN ${key}::text::uuid END
      ORDER BY (slug = ${key}) DESC LIMIT 1
    ) LIMIT 1
  """
  -R = Api.EditorPageResponse
  require = Action.require(R, Db.Article)
  Action.run(R, do Action.Task<R, R>:
    +article : Db.Article <- require(query,
      Api.EditorPage404{"Article not found or not owned by you"}, Api.EditorPage500{"Request failed"})
    tags : String = String.join(tag_names(Db.Article.tags(article)), ",")
    return Api.EditorPage200{Editor.page("Edit article", Some{slug},
      Db.Article.title(article), Db.Article.description(article), Db.Article.body(article), tags)})
