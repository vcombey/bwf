import Base
import Bwf.Db as Db
import ../../../openapi.yaml as Api
import Bwf.Sql as Sql
import Bwf.Controller as Controller
import ../../../View/Editor.bsx as Editor

def tag_names(tags: List<&2, Maybe<&2, String>>) -> List<&2, String>:
  match tags:
    case Nil{}: []
    case None{} <> rest: tag_names(rest)
    case Some{tag} <> rest: tag <> tag_names(rest)

def editable(slug: Api.ArticleSlug, result: Sql.Outcome(Maybe<&2, Db.Article>)) -> Api.EditorPageResponse:
  match result:
    case Fail{_}: Api.EditorPage500{"Request failed"}
    case Done{Some{+article}}:
      tags = String.join(tag_names(Db.Article.tags(article)), ",")
      Api.EditorPage200{Editor.page("Edit article", Some{slug},
        Db.Article.title(article), Db.Article.description(article), Db.Article.body(article), tags)}
    case Done{None{}}: Api.EditorPage404{"Article not found or not owned by you"}

def action(context: Controller.SignedIn, slug: Api.ArticleSlug) -> IO(Api.EditorPageResponse):
  Controller.SignedIn{database, raw_user, _} = context
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +address = slug
  +key = Api.encode_ArticleSlug(address)
  do IO<Api.EditorPageResponse>:
    article <- sql(database) as Db.Article """
      SELECT a.* FROM articles a
      WHERE a.author_id = ${user} AND a.id = (
        SELECT id FROM articles WHERE slug = ${key} OR legacy_id = ${key}
           OR id = CASE WHEN ${key}::text ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
                        THEN ${key}::text::uuid END
        ORDER BY (slug = ${key}) DESC LIMIT 1
      ) LIMIT 1
    """
    return editable(address, article)
