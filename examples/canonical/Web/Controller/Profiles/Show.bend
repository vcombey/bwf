import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/Session.bend as Session
import ../../Responses.bend as Responses
import ../../View/Feed.bsx as Feed
import ../../View/Profile.bsx as View

def feed_destination(favorites: Bool, username: Api.Username) -> Api.Destination:
  match favorites:
    case True{}: Api.target_profileFavorites(username, None{})
    case False{}: Api.target_profile(username, None{})

def rendered(fragment: Bool, +username: Api.Username, rows: Sql.Outcome(List<&2, Api.ArticleView>), profile: Api.Profile, viewer: String, favorites: Bool, page: U32) -> Api.ProfilePageResponse:
  match fragment rows:
    case _ Fail{_}: Api.ProfilePage500{"Request failed"}
    case True{} Done{items}: Api.ProfilePage200Fragment{Feed.list(feed_destination(favorites, username), items, Bool.not(String.is_empty(viewer)), page)}
    case False{} Done{items}: Api.ProfilePage200{"Profile • Journal", View.page(feed_destination(favorites, username), username, profile, items, Bool.not(String.is_empty(viewer)), page)}

def found(fragment: Bool, profile: Sql.Outcome(Maybe<&2, Api.Profile>), database: String, +viewer: String, +username: Api.Username, +favorites: Bool, +page: U32) -> IO(Api.ProfilePageResponse):
  match profile:
    case Fail{_}: IO.pure(Api.ProfilePageResponse, Api.ProfilePage500{"Request failed"})
    case Done{None{}}: IO.pure(Api.ProfilePageResponse, Api.ProfilePage404{"Profile not found"})
    case Done{Some{person}}:
      +name = Api.encode_Username(username)
      offset = {Sql.Integer{U32.show(U32.mul(page, 10))} : Sql.Integer}
      do IO<Api.ProfilePageResponse>:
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
        return rendered(fragment, username, Responses.article_rows(rows), person, viewer, favorites, page)

def display(context: Controller.Context, fragment: Bool, +username: Api.Username, number: Maybe<&2, Api.PageNumber>, favorites: Bool) -> IO(Api.ProfilePageResponse):
  Controller.Context{config, session} = context
  +database = Controller.database(config)
  +viewer = Text.value_or(Session.user_id(session), "")
  page_number = Maybe.map(&2, Api.PageNumber, U32, \{Api.PageNumber: n => _ => n}, number)
  page = Maybe.default(&2, U32, page_number, 0)
  do IO<Api.ProfilePageResponse>:
    person <- sql(database) as Api.Profile """
      SELECT u.username, COALESCE(u.bio, '') AS bio, COALESCE(u.image, '') AS image,
        EXISTS (SELECT FROM follows f WHERE f.followed = u.id AND f.follower = ${viewer}) AS following,
        COALESCE(u.id = ${viewer}, false) AS owner
      FROM users u WHERE u.username = ${Api.encode_Username(username)} LIMIT 1
    """
    found(fragment, person, database, viewer, username, favorites, page)

def action(context: Controller.Context, fragment: Bool, username: Api.Username, query: Api.ProfileQuery) -> IO(Api.ProfilePageResponse):
  Api.ProfileQuery{number} = query
  display(context, fragment, username, number, False{})
