import Base
import Bwf.Db as Db
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../View/Editor.bsx as Editor

def action(context: Controller.SignedIn) -> IO(Api.MemberPageResponse):
  IO.pure(Api.MemberPageResponse, Api.MemberPage200{"Write an article", Editor.page("Write an article", None{}, "", "", "", "")})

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
      Api.EditorPage200{"Edit article", Editor.page("Edit article", Some{slug},
        Db.Article.title(article), Db.Article.description(article), Db.Article.body(article), tags)}
    case Done{None{}}: Api.EditorPage404{"Article not found or not owned by you"}

def edit(context: Controller.SignedIn, slug: Api.ArticleSlug) -> IO(Api.EditorPageResponse):
  Controller.SignedIn{database, user, _} = context
  +address = slug
  +key = Api.encode_ArticleSlug(address)
  do IO<Api.EditorPageResponse>:
    article <- sql(database) as Db.Article """
      SELECT a.* FROM (
        SELECT * FROM articles WHERE slug = ${key} OR id = ${key}
        ORDER BY (slug = ${key}) DESC LIMIT 1
      ) a WHERE a.author_id = ${user}
    """
    return editable(address, article)
