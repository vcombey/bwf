import Base
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../Application/Journal.bend as Journal
import ../../Routes.bend as Routes
import ../../View/Editor.bsx as Editor

def action(context: Controller.SignedIn, params: Unit) -> IO(Controller.Response):
  IO.pure(Controller.Response, Controller.render("Write an article", Editor.page("Write an article", Routes.path(Routes.create_article()), "", "", "", "")))

def editable(result: Sql.Outcome(Maybe<&2, Journal.Entry>)) -> Controller.Response:
  match result:
    case Fail{_}: Controller.server_error()
    case Done{Some{Journal.Entry{slug, title, description, body, _, _, tags, _, _, True{}, _}}}:
      Controller.render("Edit article", Editor.page("Edit article", Routes.url(Routes.update_article(), slug), title, description, body, tags))
    case Done{_}: Controller.text(404, "Article not found or not owned by you")

def edit(context: Controller.SignedIn, slug: String) -> IO(Controller.Response):
  Controller.SignedIn{database, user, _} = context
  do IO<Controller.Response>:
    article : Sql.Outcome(Maybe<&2, Journal.Entry>) <- Journal.article(database, user, slug)
    return editable(article)
