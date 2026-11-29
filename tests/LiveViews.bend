import Base
import ../src/Bwf/Server.bend as Server
import ../src/Bwf/Controller.bend as Controller
import ../src/Bwf/AutoRefresh.bsx as Live
import ../src/Bwf/Contract.bend as Contract
import ../src/Bwf/RefreshPolicy.bend as Refresh
import ../libs/json/Json.bend as Json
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
    return Live.watch_fragment("conditional", "/conditional?slug=" ++ Text.encode(slug), body)

def slug_field(field: Maybe<&2, Json.Json>, body: Maybe<&2, Json.Json>) -> Maybe<&2, String>:
  match field body:
    case Some{Json.Str{slug}} Some{Json.Str{_}}: Some{slug}
    case _ _: None{}

def article_slug(row: Json.Json) -> Maybe<&2, String>:
  +fields = row
  slug_field(Json.field(fields, "slug"), Json.field(fields, "body"))

def comment_article_id(field: Maybe<&2, Json.Json>) -> Maybe<&2, Sql.Id<"articles">>:
  match field:
    case Some{Json.Str{id}}: Some{Sql.Id{id}}
    case _: None{}

def comment_article(row: Json.Json) -> Maybe<&2, Sql.Id<"articles">>:
  comment_article_id(Json.field(row, "article_id"))

def article_id_matches(slug: String, id: Sql.Id<"articles">) -> Bool:
  Sql.Id{value} = id
  String.eq(slug, value)

def ArticleChanges() -> Data:
  List<&2, Refresh.Change<"articles", String>>

def CommentChanges() -> Data:
  List<&2, Refresh.Change<"article_comments", Sql.Id<"articles">>>

def SelectedChanges() -> Data:
  Sql.Pair(ArticleChanges, CommentChanges)

def selected_refresh(+slug: String, changes: SelectedChanges) -> Bool:
  (articles, comments) = changes
  Refresh.any_change(~"articles", ~String, ~String, ~String.eq, slug, articles) ||
    Refresh.any_change(~"article_comments", ~Sql.Id<"articles">, ~String, ~article_id_matches, slug, comments)

def selected_policy(slug: String) -> Refresh.Policy:
  articles = Refresh.changes(~"articles", ~String, ~Refresh.Rows{article_slug})
  comments = Refresh.changes(~"article_comments", ~Sql.Id<"articles">, ~Refresh.Rows{comment_article})
  batch = Refresh.both(~ArticleChanges, ~CommentChanges, articles, comments)
  Refresh.page_with([Refresh.filter_batch(~SelectedChanges, batch, events => selected_refresh(slug, events))])

def selected(db: String, slug: String) -> IO(Controller.Response):
  do IO<Controller.Response>:
    IO.print("render selected")
    count <- sql(db) """
      SELECT count(*) FROM articles a WHERE a.slug = ${slug}
      AND NOT EXISTS (SELECT FROM article_comments c WHERE c.article_id = a.id AND c.body = 'Hide article')
    """
    return Controller.render(show_count(count))

def selected_page(db: String, +slug: String, request: Http.Request) -> IO(Http.Response):
  do IO<Http.Response>:
    response : Controller.Response <- Contract.refresh_with_capture(selected_policy(slug), request, True{}, selected(db, slug))
    Controller.finish_live(~layout, response)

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
    case _:
      do IO<Http.Response>:
        return Http.text(404, "Not found")

def at_path(db: String, path: String, slug: String, request: Http.Request) -> IO(Http.Response):
  match path:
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
