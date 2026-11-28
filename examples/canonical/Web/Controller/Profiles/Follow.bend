import Base
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../Routes.bend as Routes

def completed(result: Sql.Outcome(Sql.Integer), username: String) -> Controller.Response:
  match result:
    case Fail{_}: Controller.server_error()
    case Done{_}: Controller.redirect_to(String, Routes.profile(), username)

def add(context: Controller.SignedIn, username: String, input: Unit) -> IO(Controller.Response):
  Controller.SignedIn{database, +user, _} = context
  +target = username
  do IO<Controller.Response>:
    result <- sql(database) """
      INSERT INTO follows (follower, followed) SELECT ${user}, id FROM users
      WHERE username = ${target} AND id <> ${user}
      ON CONFLICT DO NOTHING
    """
    return completed(result, target)

def remove(context: Controller.SignedIn, username: String, input: Unit) -> IO(Controller.Response):
  Controller.SignedIn{database, user, _} = context
  +target = username
  do IO<Controller.Response>:
    result <- sql(database) """
      DELETE FROM follows WHERE follower = ${user} AND followed = (SELECT id FROM users WHERE username = ${target})
    """
    return completed(result, target)
