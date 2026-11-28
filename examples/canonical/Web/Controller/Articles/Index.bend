import Base
import ../../../../../libs/http/Http.bend as Http
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/Cookie.bend as Cookie
import ../../../../../src/Bwf/Session.bend as Session
import ../../../Application/Journal.bend as Journal
import ../../View/Home.bsx as View

def rendered(rows: Sql.Outcome(List<&2, Journal.Entry>), tags: Sql.Outcome(List<&2, String>), signed: Bool, label: String, base: String, page: Nat) -> Controller.Response:
  match rows tags:
    case Done{items} Done{topics}: Controller.render("Bwf / Journal", View.page(items, topics, signed, label, base, page))
    case _ _: Controller.server_error()

def display(+database: String, +viewer: String, +query: List<&2, Text.Field>) -> IO(Controller.Response):
  +page = Journal.page_number(Journal.value(query, "page"), 5n, 0n)
  +tag = Journal.value(query, "tag")
  +signed = Bool.not(String.is_empty(viewer))
  +following = signed && String.eq(Journal.value(query, "feed"), "following")
  +prefix = Text.choose(String, following, "/?feed=following&", Text.choose(String, String.is_empty(tag), "/?", "/?tag=" ++ Text.encode(tag) ++ "&"))
  label = Text.choose(String, following || String.is_empty(tag), "", "#" ++ tag)
  do IO<Controller.Response>:
    rows : Sql.Outcome(List<&2, Journal.Entry>) <- Journal.entries(database, viewer, Journal.Filter{tag, "", "", following, Journal.offset_of(page)})
    tags : Sql.Outcome(List<&2, String>) <- Journal.tags(database)
    return rendered(rows, tags, signed, label, prefix ++ "page=", page)

def signed_feed(context: Controller.Context, query: List<&2, Text.Field>) -> IO(Controller.Response):
  Controller.Context{config, session} = context
  display(Controller.database(config), Text.value_or(Session.user_id(session), ""), query)

def with_cookie(cookie: Maybe<&2, String>, +config: Controller.Config, request: Http.Request, query: List<&2, Text.Field>) -> IO(Controller.Response):
  match cookie:
    case None{}: display(Controller.database(config), "", query)
    case Some{_}: Controller.with_session(config, request, context => signed_feed(context, query))

def action(config: Controller.Config, params: Unit, request: Http.Request) -> IO(Controller.Response):
  +wire = request
  query = Http.request_query(wire)
  with_cookie(Cookie.get(wire, "bwf_session"), config, wire, query)
