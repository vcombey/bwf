import Base
import ../../../openapi.yaml as Api
import Bwf.Action as Action
import Bwf.AutoRefresh as Live
import Bwf.Controller as Controller
import Bwf.Html as Html
import Bwf.Session as Session
import Bwf.Sql as Sql
import Bwf.Text as Text
import ../../../Model/Account/Following.bend as Following
import ../../../Model/Account/Identity.bend as Identity
import ../../Feed.bend as Feed

def show_avatar(visible: Bool, image: String) -> Html.Html:
  match visible:
    case True{}: <ui-avatar data-slot="avatar" aria-hidden="true"><img data-slot="avatar-image" src={image} alt="" referrerpolicy="no-referrer" /></ui-avatar>
    case False{}: <></>

def avatar(+image: String) -> Html.Html:
  show_avatar(String.starts_with(image, "https://") || String.starts_with(image, "http://"), image)

def profile_page(+destination: Api.Destination, +username: Api.Username, profile: Api.Profile, rows: List<&2, Api.ArticleView>, +signed_in: Bool, page: U32) -> Html.Html:
  Api.Profile{name, bio, image, following, owner} = profile
  <>
    <head><title>Profile • Journal</title></head>
    <header class="grid gap-3 justify-items-start wrap-anywhere">
      {avatar(image)}
      <h1 class="text-3xl font-semibold">{name}</h1>
      <p>{bio}</p>
      {Feed.follow_control(username, following, owner, signed_in)}
    </header>
    <nav class="flex flex-wrap gap-2" aria-label="Profile feeds">
      <ui-button><a data-slot="button" href={url("/profile/{username}")}>Published articles</a></ui-button>
      <ui-button><a data-slot="button" href={url("/profile/{username}/favorites")}>Favorited articles</a></ui-button>
    </nav>
    {Feed.list(destination, rows, signed_in, page)}
  </>

def feed_destination(favorites: Bool, username: Api.Username) -> Api.Destination:
  match favorites:
    case True{}: Api.target_profileFavorites(username, None{})
    case False{}: Api.target_profile(username, None{})

def rendered(fragment: Bool, +username: Api.Username, items: List<&2, Api.ArticleView>, profile: Api.Profile, viewer: Maybe<&2, Sql.Id<"users">>, favorites: Bool, page: U32) -> Api.ProfilePageResponse:
  match fragment:
    case True{}: Api.ProfilePage200Fragment{Feed.list(feed_destination(favorites, username), items, Maybe.is_some(&2, Sql.Id<"users">, viewer), page)}
    case False{}: Api.ProfilePage200{profile_page(feed_destination(favorites, username), username, profile, items, Maybe.is_some(&2, Sql.Id<"users">, viewer), page)}

def load_feed(+viewer: Maybe<&2, Sql.Id<"users">>, +name: String, +favorites: Bool, page: U32) -> IO(Sql.Outcome(List<&2, Api.ArticleView>)):
  offset = {Sql.Integer{U32.show(U32.mul(page, 10))} : Sql.Integer}
  do IO<Sql.Outcome(List<&2, Api.ArticleView>)>:
    rows <- sql as Api.ArticleView """
      SELECT a.slug AS "article.slug", a.title AS "article.title", a.description AS "article.description",
        ''::text AS "article.body", u.username AS "article.author.username",
        EXISTS (SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}) AS "article.author.following",
        COALESCE(array_remove(a.tags, NULL::text), '{}'::text[]) AS "article.tagList",
        COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS "article.favoritesCount",
        EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}) AS "article.favorited",
        COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published, false AS owner
      FROM articles a JOIN users u ON u.id = a.author_id
      WHERE (NOT ${favorites}::boolean AND u.username = ${name})
         OR (${favorites}::boolean AND EXISTS (
           SELECT FROM article_favorites f JOIN users fan ON fan.id = f.user_id
           WHERE f.article_id = a.id AND fan.username = ${name}))
      ORDER BY a.created_at DESC, a.id DESC LIMIT 11 OFFSET ${offset}::bigint
    """
    return rows

def load_profile(+viewer: Maybe<&2, Sql.Id<"users">>, username: Api.Username) -> IO(Sql.Outcome(Maybe<&2, Api.Profile>)):
  do IO<Sql.Outcome(Maybe<&2, Api.Profile>)>:
    person <- sql as Api.Profile """
      SELECT u.username, COALESCE(u.bio, '') AS bio, COALESCE(u.image, '') AS image,
        EXISTS (SELECT FROM follows f WHERE f.followed = u.id AND f.follower = ${viewer}) AS following,
        COALESCE(u.id = ${viewer}, false) AS owner
      FROM users u WHERE u.username = ${Api.encode_Username(username)} LIMIT 1
    """
    return person

def load(+viewer: Maybe<&2, Sql.Id<"users">>, fragment: Bool, +username: Api.Username, number: Maybe<&2, Api.PageNumber>, +favorites: Bool) -> IO(Api.ProfilePageResponse):
  page_number = Maybe.map(&2, Api.PageNumber, U32, \{Api.PageNumber: n => _ => n}, number)
  +page = Maybe.default(&2, U32, page_number, 0)
  Action.run(Api.ProfilePageResponse, do Action.Task<Api.ProfilePageResponse, Api.ProfilePageResponse>:
    person : Api.Profile <- Api.require_ProfilePage(Api.Profile, load_profile(viewer, username))
    rows : List<&2, Api.ArticleView> <- Api.attempt_ProfilePage(List<&2, Api.ArticleView>, load_feed(viewer, Api.encode_Username(username), favorites, page))
    return rendered(fragment, username, rows, person, viewer, favorites, page))

def display(context: Controller.Context, fragment: Bool, username: Api.Username, number: Maybe<&2, Api.PageNumber>, favorites: Bool) -> IO(Api.ProfilePageResponse):
  Controller.Context{_, session} = context
  +viewer = Identity.viewer(Session.user_id(session))
  Live.autoRefreshWith(Api.ProfilePageResponse, Following.refresh_filter(viewer), Api.ProfilePageUnchanged{},
    load(viewer, fragment, username, number, favorites))

def action(context: Controller.Context, fragment: Bool, username: Api.Username, query: Api.ProfileQuery) -> IO(Api.ProfilePageResponse):
  Api.ProfileQuery{number} = query
  display(context, fragment, username, number, False{})
