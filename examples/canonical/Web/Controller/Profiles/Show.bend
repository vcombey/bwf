import Base
import ../../../../../libs/http/Http.bend as Http
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/Route.bend as Route
import ../../../../../src/Bwf/Session.bend as Session
import ../../../Application/Journal.bend as Journal
import ../../Routes.bend as Routes
import ../../View/Profile.bsx as View

def rendered(rows: Sql.Outcome(List<&2, Journal.Entry>), profile: Journal.Profile, viewer: String, base: String, page: Nat) -> Controller.Response:
  match rows:
    case Fail{_}: Controller.server_error()
    case Done{items}: Controller.render("Profile • Journal", View.page(profile, items, Bool.not(String.is_empty(viewer)), base, page))

def found(profile: Sql.Outcome(Maybe<&2, Journal.Profile>), database: String, +viewer: String, +username: String, +favorites: Bool, +page: Nat) -> IO(Controller.Response):
  match profile:
    case Fail{_}: IO.pure(Controller.Response, Controller.server_error())
    case Done{None{}}: IO.pure(Controller.Response, Controller.text(404, "Profile not found"))
    case Done{Some{person}}:
      +base = Routes.url(Text.choose(Route.Route<String>, favorites, Routes.profile_favorites(), Routes.profile()), username)
      do IO<Controller.Response>:
        rows : Sql.Outcome(List<&2, Journal.Entry>) <- Journal.entries(database, viewer, Journal.Filter{"", Text.choose(String, favorites, "", username), Text.choose(String, favorites, username, ""), False{}, Journal.offset_of(page)})
        return rendered(rows, person, viewer, base ++ "?page=", page)

def display(context: Controller.Context, +username: String, query: List<&2, Text.Field>, favorites: Bool) -> IO(Controller.Response):
  Controller.Context{config, session} = context
  +database = Controller.database(config)
  +viewer = Text.value_or(Session.user_id(session), "")
  page = Journal.page_number(Journal.value(query, "page"), 5n, 0n)
  do IO<Controller.Response>:
    person : Sql.Outcome(Maybe<&2, Journal.Profile>) <- Journal.profile(database, viewer, username)
    found(person, database, viewer, username, favorites, page)

def action(~favorites: Bool, config: Controller.Config, username: String, request: Http.Request) -> IO(Controller.Response):
  +wire = request
  query = Http.request_query(wire)
  Controller.with_session(config, wire, context => display(context, username, query, favorites))
