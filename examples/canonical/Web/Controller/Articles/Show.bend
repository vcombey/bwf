import Base
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/Session.bend as Session
import ../../../Application/Journal.bend as Journal
import ../../View/Article.bsx as Article

def rendered(comments: Sql.Outcome(List<&2, Journal.Comment>), +entry: Journal.Entry, signed: Bool) -> Controller.Response:
  match comments:
    case Fail{_}: Controller.server_error()
    case Done{rows}:
      Journal.Entry{_, title, _, _, _, _, _, _, _, _, _} = entry
      Controller.render(title, Article.page(entry, rows, signed))

def shown(found: Sql.Outcome(Maybe<&2, Journal.Entry>), database: String, +viewer: String) -> IO(Controller.Response):
  match found:
    case Fail{_}: IO.pure(Controller.Response, Controller.server_error())
    case Done{None{}}: IO.pure(Controller.Response, Controller.text(404, "Article not found"))
    case Done{Some{+entry}}:
      Journal.Entry{slug, _, _, _, _, _, _, _, _, _, _} = entry
      do IO<Controller.Response>:
        comments : Sql.Outcome(List<&2, Journal.Comment>) <- Journal.comments(database, viewer, slug)
        return rendered(comments, entry, Bool.not(String.is_empty(viewer)))

def action(context: Controller.Context, address: String) -> IO(Controller.Response):
  Controller.Context{config, session} = context
  +database = Controller.database(config)
  +viewer = Text.value_or(Session.user_id(session), "")
  do IO<Controller.Response>:
    article : Sql.Outcome(Maybe<&2, Journal.Entry>) <- Journal.article(database, viewer, address)
    shown(article, database, viewer)
