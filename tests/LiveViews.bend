import Base
import ../src/Bwf/Server.bend as Server
import ../src/Bwf/Controller.bend as Controller
import ../src/Bwf/AutoRefresh.bsx as Live
import ../src/Bwf/Contract.bend as Contract
import ../src/Bwf/RefreshPolicy.bend as Refresh
import Bwf.Db as Db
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
        return Html.Text{"off"}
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
  Sql.Id{id} = parent
  String.eq(slug, id)

def comment_matches(slug: String, row: Db.ArticleComment) -> Bool:
  same_parent(slug, Db.ArticleComment.article_id(row))

def SelectedChanges() -> Data:
  Sql.Pair(Db.change_list(Db.table.Article{}), Db.change_list(Db.table.ArticleComment{}))

def selected_refresh(+slug: String, changes: SelectedChanges) -> Bool:
  (articles, comments) = changes
  Db.any_change(~Db.table.Article{}, ~String, ~article_matches, slug, articles) ||
    Db.any_change(~Db.table.ArticleComment{}, ~String, ~comment_matches, slug, comments)

def selected_policy(slug: String) -> Refresh.Filter:
  batch = Refresh.both(~Db.change_list(Db.table.Article{}), ~Db.change_list(Db.table.ArticleComment{}),
    Db.changes(Db.table.Article{}), Db.changes(Db.table.ArticleComment{}))
  Refresh.filter_batch(~SelectedChanges, batch, changes => selected_refresh(slug, changes))

def selected(db: String, slug: String) -> IO(Controller.Response):
  do IO<Controller.Response>:
    IO.print("render selected")
    count <- sql(db) """
      SELECT count(*) FROM articles a WHERE a.slug = ${slug}
      AND NOT EXISTS (SELECT FROM article_comments c WHERE c.article_id = a.id AND c.body = 'Hide article')
    """
    return Controller.render(show_count(count))

def selected_page(+db: String, +slug: String, request: Http.Request) -> IO(Http.Response):
  do IO<Http.Response>:
    outside <- sql(db) """SELECT count(*) FROM users"""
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

def live(action: IO(Controller.Response)) -> IO(Http.Response):
  do IO<Http.Response>:
    response : Controller.Response <- Live.autoRefreshWith(Controller.Response, Refresh.all_changes(_ => True{}), Controller.unchanged(), action)
    Controller.finish_live(~layout, response)

def route(db: String, path: String, slug: String) -> IO(Http.Response):
  match path:
    case "/comments": live(fragment(comments(db)))
    case "/articles": live(fragment(articles(db)))
    case "/conditional": live(fragment(switchable(db, slug)))
    case "/": live(home(db))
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
