import Base
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../Application/Journal.bend as Journal
import ../../Routes.bend as Routes

def text_field(fields: List<&2, Text.Field>) -> Sql.Outcome(String):
  Done{String.trim(Journal.value(fields, "body"))}

def comment_id(fields: List<&2, Text.Field>) -> Sql.Outcome(String):
  Done{Journal.value(fields, "comment")}

def completed(result: Sql.Outcome(Sql.Integer), slug: String) -> Controller.Response:
  match result:
    case Fail{_}: Controller.server_error()
    case Done{Sql.Integer{"0"}}: Controller.text(404, "Article or comment not found")
    case Done{_}: Controller.redirect_to(String, Routes.article(), slug)

def add_valid(valid: Bool, database: String, user: String, +slug: String, body: String) -> IO(Controller.Response):
  match valid:
    case False{}: IO.pure(Controller.Response, Controller.text(422, "Write a comment of 1 to 20,000 characters"))
    case True{}:
      do IO<Controller.Response>:
        result <- sql(database) """
          INSERT INTO article_comments (article_id, author_id, body)
          SELECT id, ${user}, ${body} FROM articles WHERE slug = ${slug}
        """
        return completed(result, slug)

def add(context: Controller.SignedIn, slug: String, body: String) -> IO(Controller.Response):
  Controller.SignedIn{database, user, _} = context
  +content = body
  add_valid(Nat.is_gt(String.length(content), 0n) && Nat.is_le(String.length(content), 20000n), database, user, slug, content)

def remove(context: Controller.SignedIn, slug: String, comment: String) -> IO(Controller.Response):
  Controller.SignedIn{database, user, _} = context
  +target = slug
  do IO<Controller.Response>:
    result <- sql(database) """
      DELETE FROM article_comments
      WHERE id::text = ${comment} AND author_id = ${user}
        AND article_id = (SELECT id FROM articles WHERE slug = ${target})
    """
    return completed(result, target)
