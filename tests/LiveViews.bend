import Base
import ../src/Bwf/Server.bend as Server
import ../src/Bwf/Controller.bend as Controller
import ../src/Bwf/AutoRefresh.bsx as Live
import ../libs/html/Html.bend as Html
import ../libs/http/Text.bend as Text
import ../libs/http/Http.bend as Http
import ../libs/openapi/Url.bend as Url
import ../libs/sql/Sql.bend as Sql

def layout(body: Html.Html) -> Html.Html:
  Html.Element{"html", [], [Html.Element{"head", [], [Live.assets()]}, Html.Element{"body", [], [body]}]}

def show_count(outcome: Sql.Outcome(Sql.Integer)) -> Html.Html:
  match outcome:
    case Done{Sql.Integer{n}}: Html.Text{n}
    case Fail{error}: Html.Text{error}

def comments(db: String) -> IO(Html.Html):
  do IO<Html.Html>:
    IO.print("render comments")
    count <- sql(db) """SELECT count(*) FROM article_comments"""
    return Live.watch_contents("/comments", show_count(count))

def articles(db: String) -> IO(Html.Html):
  do IO<Html.Html>:
    IO.print("render articles")
    count <- sql(db) """SELECT count(*) FROM articles"""
    return Live.watch_fragment("articles", "/articles", show_count(count))

def conditional(db: String, enabled: Bool) -> IO(Html.Html):
  match enabled:
    case False{}: IO.pure(Html.Html, Html.Text{"off"})
    case True{}:
      do IO<Html.Html>:
        value <- sql(db) """SELECT count(*) FROM article_comments"""
        return show_count(value)

def is_enabled(result: Sql.Outcome(Bool)) -> Bool:
  match result:
    case Done{yes}: yes
    case Fail{_}: False{}

def switchable(+db: String, +slug: String) -> IO(Html.Html):
  do IO<Html.Html>:
    IO.print("render conditional")
    enabled <- sql(db) """SELECT EXISTS (SELECT 1 FROM articles WHERE slug = ${slug})"""
    body : Html.Html <- conditional(db, is_enabled(enabled))
    return Live.watch_fragment("conditional", "/conditional?slug=" ++ Text.encode(slug), body)

def route(+db: String, path: String, slug: String) -> IO(Http.Response):
  match path:
    case "/comments":
      do IO<Http.Response>:
        content : Html.Html <- comments(db)
        Controller.finish_live(~layout, Controller.render_fragment(content))
    case "/articles":
      do IO<Http.Response>:
        content : Html.Html <- articles(db)
        Controller.finish_live(~layout, Controller.render_fragment(content))
    case "/conditional":
      do IO<Http.Response>:
        content : Html.Html <- switchable(db, slug)
        Controller.finish_live(~layout, Controller.render_fragment(content))
    case "/":
      do IO<Http.Response>:
        left : Html.Html <- comments(db)
        right : Html.Html <- articles(db)
        Controller.finish_live(~layout, Controller.render(Html.Fragment{[Html.Element{"head", [], [Html.Element{"title", [], [Html.Text{"Live views"}]}]}, Live.watch_page(), Html.Element{"div", [Text.Field{"id", "comments"}], [left]}, right]}))
    case _: IO.pure(Http.Response, Http.text(404, "Not found"))

def app(db: String, request: Http.Request) -> IO(Http.Response):
  +input = request
  route(db, Http.request_path(input), Text.value_or(Text.lookup(Http.request_query(input), "slug"), ""))

def serve(db: String, port: Result<&2, &2, String, U32>) -> IO(Unit):
  match port:
    case Done{n}: Server.serve_with_refresh(~String, ~app, ~(value => value), db, "127.0.0.1", n)
    case Fail{err}: IO.die(Unit, 1, err)

def main() -> IO(Unit):
  do IO<Unit>:
    db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    port : String <- IO.try(String, IO.get_env("BWF_TEST_PORT"))
    serve(db, Url.parse_u32(port))
