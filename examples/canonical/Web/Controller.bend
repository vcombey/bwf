import Base
import ../../../libs/http/Text.bend as Text
import ../../../libs/http/Http.bend as Http
import ../../../libs/html/Html.bend as Html
import ../../../libs/json/Json.bend as Json
import ../../../libs/sql/Sql.bend as Sql
import ../../../libs/schema/Schema.bend as Schema
import ../../../libs/openapi/OpenApi.bend as OpenApi
import ../../../src/Bwf/Route.bend as Route
import ../../../src/Bwf/Session.bend as Session
import ../../../src/Bwf/Cookie.bend as Cookie
import ../../../src/Bwf/Csrf.bend as Csrf
import ../../../src/Bwf/Auth.bend as Auth
import ../../../src/Bwf/Form.bend as Form
import ../Application/Queries.bend as Queries
import ./Routes.bend as Routes
import ./View.bend as View

type Action is Data:
  Home{}
  Editor{}
  Account{}
  Health{}
  Api{}
  Docs{}
  Article{id: String}
  Delete{id: String}
  Register{}
  Login{}
  Logout{}
  Create{}
  Missing{}
  WrongMethod{allowed: String}

def method_action(+method: String, +expected: String, action: Action) -> Action:
  Text.choose(Action, String.eq(method, expected) || (String.eq(method, "HEAD") && String.eq(expected, "GET")), action, WrongMethod{expected})

def article_action(method: String, result: Result<&2, &2, String, String>, fallback: Action) -> Action:
  match result:
    case Done{id}: method_action(method, "GET", Article{id})
    case Fail{e}: fallback

def delete_action(method: String, result: Result<&2, &2, String, String>) -> Action:
  match result:
    case Done{id}: method_action(method, "POST", Delete{id})
    case Fail{e}: Missing{}

def resolve(+request: Http.Request) -> Action:
  +path = Http.request_path(request)
  +method = Http.request_method(request)
  Text.choose(Action, String.eq(path, "/"), method_action(method, "GET", Home{}),
    Text.choose(Action, String.eq(path, "/articles/new"), method_action(method, "GET", Editor{}),
      Text.choose(Action, String.eq(path, "/login"), Text.choose(Action, String.eq(method, "POST"), Login{}, method_action(method, "GET", Account{})),
        Text.choose(Action, String.eq(path, "/register"), method_action(method, "POST", Register{}),
          Text.choose(Action, String.eq(path, "/logout"), method_action(method, "POST", Logout{}),
            Text.choose(Action, String.eq(path, "/articles"), method_action(method, "POST", Create{}),
              Text.choose(Action, String.eq(path, "/api/articles"), method_action(method, "GET", Api{}),
                Text.choose(Action, String.eq(path, "/docs/openapi.json"), method_action(method, "GET", Docs{}),
                  Text.choose(Action, String.eq(path, "/healthz"), method_action(method, "GET", Health{}),
                    article_action(method, Route.match_path(String, Routes.show_article(), request), delete_action(method, Route.match_path(String, Routes.delete_article(), request))))))))))))

def fail() -> Http.Response:
  Http.text(500, "Request failed")

def json_response(result: Result<&2, &2, String, String>) -> Http.Response:
  match result:
    case Done{text}: Http.json(200, text)
    case Fail{error}: fail()

def article_json(row: Queries.ListArticlesRow) -> Json.Json:
  Queries.ListArticlesRow{id, title, body, author} = row
  Json.Obj{[("id", Json.Str{id}), ("title", Json.Str{title}), ("body", Json.Str{body}), ("author_id", Json.Str{author})]}

def articles_json(rows: List<&2, Queries.ListArticlesRow>) -> List<&2, Json.Json>:
  match rows:
    case Nil{}: []
    case h <> t: article_json(h) <> articles_json(t)

def listed(result: Result<&2, &2, String, List<&2, Queries.ListArticlesRow>>, api: Bool) -> Http.Response:
  match result:
    case Fail{e}: fail()
    case Done{+rows}: Text.choose(Http.Response, api, json_response(Json.render(Json.Arr{articles_json(rows)})), Http.html(200, View.home(rows)))

def shown(result: Result<&2, &2, String, List<&2, Queries.FindArticleRow>>, session: Session.Session) -> Http.Response:
  match result:
    case Fail{e}: fail()
    case Done{row <> Nil{}}: Http.html(200, View.article(row, session))
    case Done{_}: Http.text(404, "Article not found")

def editor(user: Maybe<&2, String>, session: Session.Session) -> Http.Response:
  match user:
    case None{}: Http.redirect("/login")
    case Some{id}: Http.html(200, View.editor(session))

def docs() -> Http.Response:
  json_response(Json.render(OpenApi.document("Bwf Journal", "0.1.0", [OpenApi.endpoint(Route.method_of(Unit, Routes.api_articles()), Route.pattern_of(Unit, Routes.api_articles()), "List articles", Schema.array(Schema.object([("id", Schema.text()), ("title", Schema.text()), ("body", Schema.text()), ("author_id", Schema.text())], ["id", "title", "body", "author_id"])))])))

def login_result(result: Result<&2, &2, String, Session.Session>) -> Http.Response:
  match result:
    case Fail{e}: fail()
    case Done{session}: Session.cookie(session, False{}, Http.redirect("/"))

def authenticate(ok: Bool, database: String, session: Session.Session, user: String) -> IO(Http.Response):
  match ok:
    case False{}: IO.pure(Http.Response, Http.text(401, "Invalid credentials"))
    case True{}:
      do IO<Http.Response>:
        result : Result<&2, &2, String, Session.Session> <- Auth.login(database, session, user)
        return login_result(result)

def user_found(result: Result<&2, &2, String, List<&2, Queries.FindUserRow>>, database: String, session: Session.Session, password: String) -> IO(Http.Response):
  match result:
    case Fail{e}: IO.pure(Http.Response, fail())
    case Done{Queries.FindUserRow{id, hash} <> Nil{}}:
      do IO<Http.Response>:
        ok : Bool <- Auth.verify(password, hash)
        authenticate(ok, database, session, id)
    case Done{_}: IO.pure(Http.Response, Http.text(401, "Invalid credentials"))

def registered(result: Result<&2, &2, String, List<&2, Queries.CreateUserRow>>, database: String, session: Session.Session) -> IO(Http.Response):
  match result:
    case Fail{e}: IO.pure(Http.Response, Http.text(409, "Cannot create account"))
    case Done{Queries.CreateUserRow{id} <> Nil{}}: authenticate(True{}, database, session, id)
    case Done{_}: IO.pure(Http.Response, fail())

def register_hash(result: Result<&1, &1, U32 & String, String>, +database: String, session: Session.Session, email: String) -> IO(Http.Response):
  match result:
    case Fail{e}: IO.pure(Http.Response, fail())
    case Done{hash}:
      do IO<Http.Response>:
        id : String <- Session.random_token(4n)
        result : Result<&2, &2, String, List<&2, Queries.CreateUserRow>> <- Queries.create_user(database, id, email, hash)
        registered(result, database, session)

def register_valid(ok: Bool, database: String, session: Session.Session, email: String, password: String) -> IO(Http.Response):
  match ok:
    case False{}: IO.pure(Http.Response, Http.text(422, "Use a valid email and a password of 12 to 256 characters"))
    case True{}:
      do IO<Http.Response>:
        hash : Result<&1, &1, U32 & String, String> <- Auth.hash(password)
        register_hash(hash, database, session, email)

def created(result: Result<&2, &2, String, List<&2, Queries.CreateArticleRow>>) -> Http.Response:
  match result:
    case Fail{e}: fail()
    case Done{Queries.CreateArticleRow{id, title, body, author} <> Nil{}}: Http.redirect("/articles/" ++ Text.encode(id))
    case Done{_}: fail()

def create_valid(ok: Bool, database: String, user: String, title: String, body: String) -> IO(Http.Response):
  match ok:
    case False{}: IO.pure(Http.Response, Http.text(422, "Title required (200 characters maximum); body maximum 20000"))
    case True{}:
      do IO<Http.Response>:
        id : String <- Session.random_token(4n)
        result : Result<&2, &2, String, List<&2, Queries.CreateArticleRow>> <- Queries.create_article(database, id, user, title, body)
        return created(result)

def create_authenticated(user: Maybe<&2, String>, database: String, +fields: List<&2, Text.Field>) -> IO(Http.Response):
  match user:
    case None{}: IO.pure(Http.Response, Http.text(401, "Sign in first"))
    case Some{id}:
      +title = String.trim(Text.value_or(Text.lookup(fields, "title"), ""))
      +body = Text.value_or(Text.lookup(fields, "body"), "")
      create_valid(Bool.not(String.is_empty(title)) && Nat.is_le(String.length(title), 200n) && Nat.is_le(String.length(body), 20000n), database, id, title, body)

def deleted(result: Result<&2, &2, String, List<&2, Queries.DeleteArticleRow>>) -> Http.Response:
  match result:
    case Fail{e}: fail()
    case Done{_ <> Nil{}}: Http.redirect("/")
    case Done{_}: Http.text(404, "Article not found or not owned by you")

def delete_authenticated(user: Maybe<&2, String>, database: String, id: String) -> IO(Http.Response):
  match user:
    case None{}: IO.pure(Http.Response, Http.text(401, "Sign in first"))
    case Some{author}:
      do IO<Http.Response>:
        result : Result<&2, &2, String, List<&2, Queries.DeleteArticleRow>> <- Queries.delete_article(database, id, author)
        return deleted(result)

def logged_out(result: Result<&2, &2, String, Sql.Rows>) -> Http.Response:
  match result:
    case Fail{e}: fail()
    case Done{_}: Cookie.set("bwf_session", "", False{}, 0, Http.redirect("/"))

def mutation(action: Action, +database: String, session: Session.Session, +fields: List<&2, Text.Field>) -> IO(Http.Response):
  match action:
    case Register{}:
      +email = String.to_lower(String.trim(Text.value_or(Text.lookup(fields, "email"), "")))
      +password = Text.value_or(Text.lookup(fields, "password"), "")
      register_valid(String.contains(email, "@") && Nat.is_le(String.length(email), 254n) && Nat.is_ge(String.length(password), 12n) && Nat.is_le(String.length(password), 256n), database, session, email, password)
    case Login{}:
      do IO<Http.Response>:
        result : Result<&2, &2, String, List<&2, Queries.FindUserRow>> <- Queries.find_user(database, String.to_lower(String.trim(Text.value_or(Text.lookup(fields, "email"), ""))))
        user_found(result, database, session, Text.value_or(Text.lookup(fields, "password"), ""))
    case Logout{}:
      do IO<Http.Response>:
        result : Result<&2, &2, String, Sql.Rows> <- Session.destroy(database, session)
        return logged_out(result)
    case Create{}: create_authenticated(Session.user_id(session), database, fields)
    case Delete{id}: delete_authenticated(Session.user_id(session), database, id)
    case _: IO.pure(Http.Response, Http.text(404, "Not found"))

def csrf_checked(ok: Bool, action: Action, database: String, session: Session.Session, fields: List<&2, Text.Field>) -> IO(Http.Response):
  match ok:
    case False{}: IO.pure(Http.Response, Http.text(403, "Invalid CSRF token"))
    case True{}: mutation(action, database, session, fields)

def form_parsed(result: Result<&2, &2, String, List<&2, Text.Field>>, action: Action, database: String, +session: Session.Session, request: Http.Request) -> IO(Http.Response):
  match result:
    case Fail{error}: IO.pure(Http.Response, Http.text(400, error))
    case Done{+fields}:
      do IO<Http.Response>:
        valid : Bool <- Csrf.validate(session, request, fields)
        csrf_checked(valid, action, database, session, fields)

def action(action: Action, database: String, +session: Session.Session, +request: Http.Request) -> IO(Http.Response):
  match action:
    case Home{}:
      do IO<Http.Response>:
        rows : Result<&2, &2, String, List<&2, Queries.ListArticlesRow>> <- Queries.list_articles(database)
        return listed(rows, False{})
    case Api{}:
      do IO<Http.Response>:
        rows : Result<&2, &2, String, List<&2, Queries.ListArticlesRow>> <- Queries.list_articles(database)
        return listed(rows, True{})
    case Article{id}:
      do IO<Http.Response>:
        rows : Result<&2, &2, String, List<&2, Queries.FindArticleRow>> <- Queries.find_article(database, id)
        return shown(rows, session)
    case Editor{}: IO.pure(Http.Response, editor(Session.user_id(session), session))
    case Account{}: IO.pure(Http.Response, Http.html(200, View.account(session)))
    case Health{}: IO.pure(Http.Response, Http.text(200, "ok"))
    case Docs{}: IO.pure(Http.Response, docs())
    case Missing{}: IO.pure(Http.Response, Http.text(404, "Not found"))
    case WrongMethod{allowed}: IO.pure(Http.Response, Http.with_header("Allow", allowed, Http.text(405, "Method not allowed")))
    case _: form_parsed(Form.parse(request), action, database, session, request)

def session_ready(result: Result<&2, &2, String, Session.Session>, database: String, +request: Http.Request) -> IO(Http.Response):
  match result:
    case Fail{e}: IO.pure(Http.Response, fail())
    case Done{+session}:
      do IO<Http.Response>:
        response : Http.Response <- action(resolve(request), database, session, request)
        return Session.cookie(session, False{}, response)

def session_loaded(result: Result<&2, &2, String, Maybe<&2, Session.Session>>, +database: String, +request: Http.Request) -> IO(Http.Response):
  match result:
    case Fail{e}: IO.pure(Http.Response, fail())
    case Done{Some{session}}: action(resolve(request), database, session, request)
    case Done{None{}}:
      do IO<Http.Response>:
        result : Result<&2, &2, String, Session.Session> <- Session.create(database)
        session_ready(result, database, request)

def configured(+database: String, +request: Http.Request) -> IO(Http.Response):
  do IO<Http.Response>:
    result : Result<&2, &2, String, Maybe<&2, Session.Session>> <- Session.load(database, request)
    session_loaded(result, database, request)

def configuration(result: Result<&1, &1, U32 & String, String>, request: Http.Request) -> IO(Http.Response):
  match result:
    case Fail{e}: IO.pure(Http.Response, fail())
    case Done{database}: configured(database, request)

def app(request: Http.Request) -> IO(Http.Response):
  do IO<Http.Response>:
    config : Result<&1, &1, U32 & String, String> <- IO.get_env("DATABASE_URL")
    configuration(config, request)
