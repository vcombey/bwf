import Base
import ../../../Application/FeedPages.bend as Pages
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/Session.bend as Session
import ../../../Application/Journal.bend as Journal
import ../../View/Profile.bsx as View

def rendered(username: Api.Username, rows: Sql.Outcome(List<&2, Journal.Entry>), profile: Journal.Profile, viewer: String, pages: Pages.Feed, page: U32) -> Api.ProfilePageResponse:
  match rows:
    case Fail{_}: Api.ProfilePage500{"Request failed"}
    case Done{items}: Api.ProfilePage200{"Profile • Journal", View.page(username, profile, items, Bool.not(String.is_empty(viewer)), pages, page)}

def found(profile: Sql.Outcome(Maybe<&2, Journal.Profile>), database: String, +viewer: String, +username: Api.Username, +favorites: Bool, +page: U32) -> IO(Api.ProfilePageResponse):
  match profile:
    case Fail{_}: IO.pure(Api.ProfilePageResponse, Api.ProfilePage500{"Request failed"})
    case Done{None{}}: IO.pure(Api.ProfilePageResponse, Api.ProfilePage404{"Profile not found"})
    case Done{Some{person}}:
      +name = Api.encode_Username(username)
      do IO<Api.ProfilePageResponse>:
        rows : Sql.Outcome(List<&2, Journal.Entry>) <- Journal.entries(database, viewer, Journal.Filter{"", Text.choose(String, favorites, "", name), Text.choose(String, favorites, name, ""), False{}, Journal.offset_of(page)})
        return rendered(username, rows, person, viewer, Pages.Profile{username, favorites}, page)

def display(context: Controller.Context, +username: Api.Username, number: Maybe<&2, Api.PageNumber>, favorites: Bool) -> IO(Api.ProfilePageResponse):
  Controller.Context{config, session} = context
  +database = Controller.database(config)
  +viewer = Text.value_or(Session.user_id(session), "")
  page = Pages.number(number)
  do IO<Api.ProfilePageResponse>:
    person <- sql(database) as Journal.Profile """
      SELECT u.username, COALESCE(u.bio, '') AS bio, COALESCE(u.image, '') AS image,
        EXISTS (SELECT FROM follows f WHERE f.followed = u.id AND f.follower = ${viewer}) AS following,
        COALESCE(u.id = ${viewer}, false) AS owner
      FROM users u WHERE u.username = ${Api.encode_Username(username)} LIMIT 1
    """
    found(person, database, viewer, username, favorites, page)

def action(context: Controller.Context, username: Api.Username, query: Api.ProfileQuery) -> IO(Api.ProfilePageResponse):
  Api.ProfileQuery{number} = query
  display(context, username, number, False{})

def favorites(context: Controller.Context, username: Api.Username, query: Api.ProfileFavoritesQuery) -> IO(Api.ProfilePageResponse):
  Api.ProfileFavoritesQuery{number} = query
  display(context, username, number, True{})
