import Base
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../Routes.bend as Routes

def completed(result: Sql.Outcome(Sql.Integer), slug: String) -> Controller.Response:
  match result:
    case Fail{_}: Controller.server_error()
    case Done{_}: Controller.redirect_to(String, Routes.article(), slug)

def add(context: Controller.SignedIn, slug: String, input: Unit) -> IO(Controller.Response):
  Controller.SignedIn{database, user, _} = context
  +target = slug
  do IO<Controller.Response>:
    result <- sql(database) """
      INSERT INTO article_favorites (user_id, article_id) SELECT ${user}, id FROM articles WHERE slug = ${target}
      ON CONFLICT DO NOTHING
    """
    return completed(result, target)

def remove(context: Controller.SignedIn, slug: String, input: Unit) -> IO(Controller.Response):
  Controller.SignedIn{database, user, _} = context
  +target = slug
  do IO<Controller.Response>:
    result <- sql(database) """
      DELETE FROM article_favorites WHERE user_id = ${user} AND article_id = (SELECT id FROM articles WHERE slug = ${target})
    """
    return completed(result, target)
