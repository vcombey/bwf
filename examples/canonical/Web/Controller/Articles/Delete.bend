import Base
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../Routes.bend as Routes

def deleted(result: Result<&2, &2, String, Maybe<&2, String>>) -> Controller.Response:
  match result:
    case Fail{_}: Controller.server_error()
    case Done{Some{_}}: Controller.redirect_to(Unit, Routes.home(), Unit{})
    case Done{None{}}: Controller.text(404, "Article not found or not owned by you")

def action(context: Controller.SignedIn, id: String, input: Unit) -> IO(Controller.Response):
  Controller.SignedIn{database, author, _} = context
  do IO<Controller.Response>:
    result <- sql(database) """
      DELETE FROM articles
      WHERE slug = ${id} AND author_id = ${author}
      RETURNING id
    """
    return deleted(result)
