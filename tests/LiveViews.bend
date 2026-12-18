import Base
import bend-web-framework@0.1.2.0/Server.bend as Server
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/AutoRefresh.bend as Live
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/RefreshPolicy.bend as Refresh
import ../examples/canonical/Gen/Db.bend as Db
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Url.bend as Url
import bend-web-framework@0.1.2.0/Sql.bend as Sql

def layout(body: Html.Html) -> Html.Html:
  Html.Element{"html", [], [Html.Element{"head", [], [Live.assets()]}, Html.Element{"body", [], [body]}]}

def show_count(outcome: Sql.Outcome(Sql.Integer)) -> Html.Html:
  match outcome:
    case Done{Sql.Integer{n}}: Html.BwfTextNode{n}
    case Fail{error}: Html.BwfTextNode{error}

def comments(db: String) -> IO(Html.Html):
  do IO<Html.Html>:
    IO.print("render comments")
    count <- sql(db) """SELECT count(*) FROM article_comments"""
    return show_count(count)

def articles(db: String) -> IO(Html.Html):
  do IO<Html.Html>:
    IO.print("render articles")
    count <- sql(db) """SELECT count(*) FROM articles"""
    return Html.Element{"div", [Text.Field{"id", "articles"}], [show_count(count)]}

def conditional(db: String, enabled: Bool) -> IO(Html.Html):
  match enabled:
    case False{}:
      do IO<Html.Html>:
        return Html.BwfTextNode{"off"}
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
    return Html.Element{"div", [Text.Field{"id", "conditional"}], [body]}

def article_matches(slug: String, row: Db.Article) -> Bool:
  String.eq(slug, Db.Article.slug(row))

def same_parent(slug: String, parent: Sql.Id<"articles">) -> Bool:
  Sql.Id{id, _} = parent
  String.eq(slug, id)

def comment_matches(slug: String, row: Db.ArticleComment) -> Bool:
  same_parent(slug, Db.ArticleComment.article_id(row))

def selected_policy(+slug: String) -> Refresh.Filter:
  Db.watch_lists([Db.table.Article{}, Db.table.ArticleComment{}], articles => comments =>
    Db.any_change(~Db.table.Article{}, ~String, ~article_matches, slug, articles) ||
      Db.any_change(~Db.table.ArticleComment{}, ~String, ~comment_matches, slug, comments))

def selected(db: String, slug: String) -> IO(Controller.Response):
  do IO<Controller.Response>:
    IO.print("render selected")
    count <- sql(db) """
      SELECT count(*) FROM articles a JOIN users u ON u.id = a.author_id WHERE a.slug = ${slug}
      AND NOT EXISTS (SELECT FROM article_comments c WHERE c.article_id = a.id AND c.body = 'Hide article')
    """
    return Controller.render(show_count(count))

def selected_page(+db: String, +slug: String, request: Http.Request) -> IO(Http.Response):
  do IO<Http.Response>:
    IO.print("enter selected")
    response : Controller.Response <- Live.autoRefreshWith(Controller.Response, selected_policy(slug), Controller.unchanged(), selected(db, slug))
    Controller.finish_live(~layout, response)

def fragment(content: IO(Html.Html)) -> IO(Controller.Response):
  do IO<Controller.Response>:
    body : Html.Html <- content
    return Controller.render_fragment(body)

def home(+db: String) -> IO(Controller.Response):
  do IO<Controller.Response>:
    left : Html.Html <- comments(db)
    right : Html.Html <- articles(db)
    return Controller.render(Html.Fragment{[Html.Element{"div", [Text.Field{"id", "comments"}], [left]}, right]})

def live(tables: List<&2, Db.table_type>, action: IO(Controller.Response)) -> IO(Http.Response):
  do IO<Http.Response>:
    response : Controller.Response <- Live.autoRefreshWith(Controller.Response, Db.watch(tables, _ => True{}), Controller.unchanged(), action)
    Controller.finish_live(~layout, response)

def route(db: String, path: String, slug: String) -> IO(Http.Response):
  match path:
    case "/comments": live([Db.table.ArticleComment{}], fragment(comments(db)))
    case "/articles": live([Db.table.Article{}], fragment(articles(db)))
    case "/conditional": live([Db.table.Article{}, Db.table.ArticleComment{}], fragment(switchable(db, slug)))
    case "/": live([Db.table.Article{}, Db.table.ArticleComment{}], home(db))
    case _:
      do IO<Http.Response>:
        return Http.text(404, "Not found")

def protected_response(allowed: Bool, db: String, slug: String, request: Http.Request) -> IO(Http.Response):
  match allowed:
    case True{}: selected_page(db, slug, request)
    case False{}: IO.pure(Http.Response, Http.text(403, "Access revoked"))

def protected_page(+db: String, +slug: String, +request: Http.Request) -> IO(Http.Response):
  do IO<Http.Response>:
    allowed <- sql(db) """SELECT EXISTS (SELECT FROM articles WHERE slug = ${slug})"""
    protected_response(is_enabled(allowed) && String.eq(Text.value_or(Http.header(request, "x-report-view"), ""), "reader"),
      db, slug, request)

def at_path(db: String, path: String, slug: String, request: Http.Request) -> IO(Http.Response):
  match path:
    case "/protected": protected_page(db, slug, request)
    case "/selected": selected_page(db, slug, request)
    case path: route(db, path, slug)

def app(db: String, request: Http.Request) -> IO(Http.Response):
  +input = request
  slug = Text.value_or(Text.lookup(Http.request_query(input), "slug"), "")
  at_path(db, Http.request_path(input), slug, input)

def serve(db: String, port: Result<&2, &2, String, U32>) -> IO(Unit):
  match port:
    case Done{n}: Server.serve_with_refresh(~String, ~app, ~(value => value), db, "127.0.0.1", n)
    case Fail{err}: IO.die(Unit, 1, err)

def main() -> IO(Unit):
  do IO<Unit>:
    db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    port : String <- IO.try(String, IO.get_env("BWF_TEST_PORT"))
    serve(db, Url.parse_u32(port))
