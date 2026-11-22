import Base
import ./generated/query.bend as Q
import ./generated/view.bend as View

def published() -> Q.Params:
  Q.Params{True{}}

def text(value: Maybe<&2, String>) -> String:
  match value:
    case None{}:
      ""
    case Some{s}:
      s

def note(row: Q.Row) -> View.Html:
  match row:
    case Q.Row{heading, body}:
      View.render(text(heading), text(body))

def print_html(html: View.Html) -> IO(Unit):
  match html:
    case View.Html{markup}:
      IO.print(markup)

def bool_text(flag: Bool) -> String:
  match flag:
    case True{}:
      "true"
    case False{}:
      "false"

def fetch(sql: String, published: String) -> IO(Result<&1, &1, U32 & String, Maybe<&2, String>>):
  import "./postgres.c"

def field(value: String) -> Maybe<&2, String>:
  match value:
    case SCon{Chr{49}, rest}:
      Some{rest}
    case _:
      None{}

def decode(fields: List<&2, String>) -> IO(Maybe<&2, Q.Row>):
  match fields:
    case [heading, body]:
      IO.pure(Maybe<&2, Q.Row>, Some{Q.Row{field(heading), field(body)}})
    case _:
      IO.die(Maybe<&2, Q.Row>, 1, "Invalid PostgreSQL bridge response")

def row_from(result: Maybe<&2, String>) -> IO(Maybe<&2, Q.Row>):
  match result:
    case None{}:
      IO.pure(Maybe<&2, Q.Row>, None{})
    case Some{wire}:
      decode(String.split(wire, Chr{0}))

def load(params: Q.Params) -> IO(Maybe<&2, Q.Row>):
  match params:
    case Q.Params{flag}:
      do IO<Maybe<&2, Q.Row>>:
        result : Maybe<&2, String> <- IO.try(Maybe<&2, String>, fetch(Q.sql(), bool_text(flag)))
        row_from(result)

def display(row: Maybe<&2, Q.Row>) -> IO(Unit):
  match row:
    case None{}:
      IO.print("No matching notes.")
    case Some{value}:
      print_html(note(value))

def main() -> IO(Unit):
  do IO<Unit>:
    row : Maybe<&2, Q.Row> <- load(published())
    display(row)
