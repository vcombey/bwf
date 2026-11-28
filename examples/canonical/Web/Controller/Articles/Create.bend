import Base
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../Application/Journal.bend as Journal
import ../../Routes.bend as Routes

type ArticleForm is Data:
  ArticleForm{title: String, description: String, body: String, tags: String}

def decode_form(fields: List<&2, Text.Field>) -> Sql.Outcome(ArticleForm):
  +values = fields
  Done{ArticleForm{String.trim(Journal.value(values, "title")), String.trim(Journal.value(values, "description")), Journal.value(values, "body"), Journal.value(values, "tags")}}

def valid_length(+value: String, maximum: Nat) -> Bool:
  Bool.not(String.is_empty(String.trim(value))) && Nat.is_le(String.length(value), maximum)

def valid(input: ArticleForm) -> Bool:
  ArticleForm{title, description, body, tags} = input
  valid_length(title, 200n) && valid_length(description, 1000n) && valid_length(body, 20000n) && Nat.is_le(String.length(tags), 1024n)

def saved(result: Sql.Outcome(Maybe<&2, String>)) -> Controller.Response:
  match result:
    case Done{Some{slug}}: Controller.redirect_to(String, Routes.article(), slug)
    case Done{None{}}: Controller.text(404, "Article not found or not owned by you")
    case Fail{_}: Controller.server_error()

def invalid_article() -> IO(Controller.Response):
  IO.pure(Controller.Response, Controller.text(422, "Title, description and body are required and must fit their length limits"))

def publish(ok: Bool, context: Controller.SignedIn, input: ArticleForm) -> IO(Controller.Response):
  match ok:
    case False{}: invalid_article()
    case True{}:
      Controller.SignedIn{database, author, _} = context
      ArticleForm{+title, description, body, tags} = input
      do IO<Controller.Response>:
        article <- sql(database) """
          INSERT INTO articles (slug, author_id, title, description, body, tags)
          VALUES (journal_slug(${title}), ${author}, ${title}, ${description}, ${body}, journal_tags(${tags}))
          RETURNING slug
        """
        return saved(article)

def action(context: Controller.SignedIn, params: Unit, input: ArticleForm) -> IO(Controller.Response):
  +form = input
  publish(valid(form), context, form)

def edit_valid(ok: Bool, context: Controller.SignedIn, slug: String, input: ArticleForm) -> IO(Controller.Response):
  match ok:
    case False{}: invalid_article()
    case True{}:
      Controller.SignedIn{database, author, _} = context
      ArticleForm{title, description, body, tags} = input
      do IO<Controller.Response>:
        article <- sql(database) """
          UPDATE articles SET title = ${title}, description = ${description}, body = ${body},
            tags = journal_tags(${tags}), updated_at = now()
          WHERE slug = ${slug} AND author_id = ${author}
          RETURNING slug
        """
        return saved(article)

def update(context: Controller.SignedIn, slug: String, input: ArticleForm) -> IO(Controller.Response):
  +form = input
  edit_valid(valid(form), context, slug, form)
