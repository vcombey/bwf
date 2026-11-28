import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../Application/Journal.bend as Journal
import ../../View/Editor.bsx as Editor

def action(context: Controller.SignedIn) -> IO(Api.MemberPageResponse):
  IO.pure(Api.MemberPageResponse, Api.MemberPage200{"Write an article", Editor.page("Write an article", None{}, "", "", "", "")})

def editable(slug: Api.ArticleSlug, result: Sql.Outcome(Maybe<&2, Journal.Entry>)) -> Api.EditorPageResponse:
  match result:
    case Fail{_}: Api.EditorPage500{"Request failed"}
    case Done{Some{Journal.Entry{_, title, description, body, _, _, tags, _, _, True{}, _}}}:
      Api.EditorPage200{"Edit article", Editor.page("Edit article", Some{slug}, title, description, body, tags)}
    case Done{_}: Api.EditorPage404{"Article not found or not owned by you"}

def edit(context: Controller.SignedIn, slug: Api.ArticleSlug) -> IO(Api.EditorPageResponse):
  Controller.SignedIn{database, user, _} = context
  +address = slug
  do IO<Api.EditorPageResponse>:
    article : Sql.Outcome(Maybe<&2, Journal.Entry>) <- Journal.article(database, user, Api.encode_ArticleSlug(address))
    return editable(address, article)
