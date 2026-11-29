import Base
import ../../../Application/Journal.openapi.yaml as Api
import Bwf.Text as Text
import Bwf.Sql as Sql
import Bwf.Action as Action
import Bwf.Controller as Controller
import Bwf.Session as Session
import ../../Responses.bend as Responses
import ../../View/Feed.bsx as Feed
import ../../View/Profile.bsx as View

def feed_destination(favorites: Bool, username: Api.Username) -> Api.Destination:
  match favorites:
    case True{}: Api.target_profileFavorites(username, None{})
    case False{}: Api.target_profile(username, None{})

def rendered(fragment: Bool, +username: Api.Username, items: List<&2, Api.ArticleView>, profile: Api.Profile, viewer: String, favorites: Bool, page: U32) -> Api.ProfilePageResponse:
  match fragment:
    case True{}: Api.ProfilePage200Fragment{Feed.list(feed_destination(favorites, username), items, Bool.not(String.is_empty(viewer)), page)}
    case False{}: Api.ProfilePage200{View.page(feed_destination(favorites, username), username, profile, items, Bool.not(String.is_empty(viewer)), page)}

def load_feed(database: String, +viewer: String, +name: String, +favorites: Bool, page: U32) -> IO(Sql.Outcome(List<&2, Api.ArticleView>)):
  offset = {Sql.Integer{U32.show(U32.mul(page, 10))} : Sql.Integer}
  do IO<Sql.Outcome(List<&2, Api.ArticleView>)>:
    rows <- sql(database) """
      SELECT COALESCE(jsonb_build_object(
        'article', jsonb_build_object(
          'slug', a.slug, 'title', a.title, 'description', a.description,
          'body', ''::text,
          'author', jsonb_build_object('username', u.username, 'following',
            EXISTS (SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer})),
          'tagList', COALESCE(to_jsonb(array_remove(a.tags, NULL::text)), '[]'::jsonb),
          'favoritesCount', (SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id),
          'favorited', EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer})
        ),
        'published', COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), ''),
        'owner', false
      ), '{}'::jsonb)
      FROM articles a JOIN users u ON u.id = a.author_id
      WHERE (NOT ${favorites}::boolean AND u.username = ${name})
         OR (${favorites}::boolean AND EXISTS (
           SELECT FROM article_favorites f JOIN users fan ON fan.id = f.user_id
           WHERE f.article_id = a.id AND fan.username = ${name}))
      ORDER BY a.created_at DESC, a.id DESC LIMIT 11 OFFSET ${offset}::bigint
    """
    return Responses.article_rows(rows)

def load_profile(database: String, +viewer: String, username: Api.Username) -> IO(Sql.Outcome(Maybe<&2, Api.Profile>)):
  do IO<Sql.Outcome(Maybe<&2, Api.Profile>)>:
    person <- sql(database) as Api.Profile """
      SELECT u.username, COALESCE(u.bio, '') AS bio, COALESCE(u.image, '') AS image,
        EXISTS (SELECT FROM follows f WHERE f.followed = u.id AND f.follower = ${viewer}) AS following,
        COALESCE(u.id = ${viewer}, false) AS owner
      FROM users u WHERE u.username = ${Api.encode_Username(username)} LIMIT 1
    """
    return person

def display(context: Controller.Context, fragment: Bool, +username: Api.Username, number: Maybe<&2, Api.PageNumber>, +favorites: Bool) -> IO(Api.ProfilePageResponse):
  Controller.Context{config, session} = context
  +database = Controller.database(config)
  +viewer = Text.value_or(Session.user_id(session), "")
  page_number = Maybe.map(&2, Api.PageNumber, U32, \{Api.PageNumber: n => _ => n}, number)
  +page = Maybe.default(&2, U32, page_number, 0)
  Action.run(Api.ProfilePageResponse, do Action.Task<Api.ProfilePageResponse, Api.ProfilePageResponse>:
    person : Api.Profile <- Api.require_ProfilePage(Api.Profile, load_profile(database, viewer, username))
    rows : List<&2, Api.ArticleView> <- Api.attempt_ProfilePage(List<&2, Api.ArticleView>, load_feed(database, viewer, Api.encode_Username(username), favorites, page))
    return rendered(fragment, username, rows, person, viewer, favorites, page))

def action(context: Controller.Context, fragment: Bool, username: Api.Username, query: Api.ProfileQuery) -> IO(Api.ProfilePageResponse):
  Api.ProfileQuery{number} = query
  display(context, fragment, username, number, False{})
