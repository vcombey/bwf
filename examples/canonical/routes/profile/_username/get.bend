import Base
import ../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Action.bend as Action
import bend-web-framework@0.1.0.0/AutoRefresh.bend as Live
import bend-web-framework@0.1.0.0/Controller.bend as Controller
import bend-web-framework@0.1.0.0/Html.bend as Html
import bend-web-framework@0.1.0.0/Session.bend as Session
import bend-web-framework@0.1.0.0/Sql.bend as Sql
import bend-web-framework@0.1.0.0/Text.bend as Text

import ../../../Model/Account/Following.bend as Following
import ../../../Model/Account/Identity.bend as Identity
import ../../Feed.bend as Feed

def show_avatar(visible: Bool, image: String) -> Html.Html:
  match visible:
    case True{}: <ui-avatar data-slot="avatar" aria-hidden="true"><img data-slot="avatar-image" src={image} alt="" referrerpolicy="no-referrer" /></ui-avatar>
    case False{}: <></>

def avatar(+image: String) -> Html.Html:
  show_avatar(String.starts_with(image, "https://") || String.starts_with(image, "http://"), image)

def profile_page(+destination: GenApi.Destination, +username: GenApi.Username, profile: GenApi.Profile, rows: List<&2, GenApi.ArticleView>, +signed_in: Bool, page: U32) -> Html.Html:
  GenApi.Profile{name, bio, image, following, owner} = profile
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

def feed_destination(favorites: Bool, username: GenApi.Username) -> GenApi.Destination:
  match favorites:
    case True{}: GenApi.target_profileFavorites(username, None{})
    case False{}: GenApi.target_profile(username, None{})

def rendered(fragment: Bool, +username: GenApi.Username, items: List<&2, GenApi.ArticleView>, profile: GenApi.Profile, viewer: Maybe<&2, Sql.Id<"users">>, favorites: Bool, page: U32) -> GenApi.ProfilePageResponse:
  match fragment:
    case True{}: GenApi.ProfilePage200Fragment{Feed.list(feed_destination(favorites, username), items, Maybe.is_some(&2, Sql.Id<"users">, viewer), page)}
    case False{}: GenApi.ProfilePage200{profile_page(feed_destination(favorites, username), username, profile, items, Maybe.is_some(&2, Sql.Id<"users">, viewer), page)}

def load_feed(+viewer: Maybe<&2, Sql.Id<"users">>, +name: String, +favorites: Bool, page: U32) -> IO(Sql.Outcome(List<&2, GenApi.ArticleView>)):
  offset = {Sql.Integer{U32.show(U32.mul(page, 10))} : Sql.Integer}
  do IO<Sql.Outcome(List<&2, GenApi.ArticleView>)>:
    rows <- sql as GenApi.ArticleView """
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

def load_profile(+viewer: Maybe<&2, Sql.Id<"users">>, username: GenApi.Username) -> IO(Sql.Outcome(Maybe<&2, GenApi.Profile>)):
  do IO<Sql.Outcome(Maybe<&2, GenApi.Profile>)>:
    person <- sql as GenApi.Profile """
      SELECT u.username, COALESCE(u.bio, '') AS bio, COALESCE(u.image, '') AS image,
        EXISTS (SELECT FROM follows f WHERE f.followed = u.id AND f.follower = ${viewer}) AS following,
        COALESCE(u.id = ${viewer}, false) AS owner
      FROM users u WHERE u.username = ${GenApi.encode_Username(username)} LIMIT 1
    """
    return person

def load(+viewer: Maybe<&2, Sql.Id<"users">>, fragment: Bool, +username: GenApi.Username, number: Maybe<&2, GenApi.PageNumber>, +favorites: Bool) -> IO(GenApi.ProfilePageResponse):
  page_number = Maybe.map(&2, GenApi.PageNumber, U32, \{GenApi.PageNumber: n => _ => n}, number)
  +page = Maybe.default(&2, U32, page_number, 0)
  Action.run(GenApi.ProfilePageResponse, do Action.Task<GenApi.ProfilePageResponse, GenApi.ProfilePageResponse>:
    person : GenApi.Profile <- GenApi.require_ProfilePage(GenApi.Profile, load_profile(viewer, username))
    rows : List<&2, GenApi.ArticleView> <- GenApi.attempt_ProfilePage(List<&2, GenApi.ArticleView>, load_feed(viewer, GenApi.encode_Username(username), favorites, page))
    return rendered(fragment, username, rows, person, viewer, favorites, page))

def display(context: Controller.Context, fragment: Bool, username: GenApi.Username, number: Maybe<&2, GenApi.PageNumber>, favorites: Bool) -> IO(GenApi.ProfilePageResponse):
  Controller.Context{_, session} = context
  +viewer = Identity.viewer(Session.user_id(session))
  Live.autoRefreshWith(GenApi.ProfilePageResponse, Following.refresh_filter(viewer), GenApi.ProfilePageUnchanged{},
    load(viewer, fragment, username, number, favorites))

def action(context: Controller.Context, fragment: Bool, username: GenApi.Username, query: GenApi.ProfileQuery) -> IO(GenApi.ProfilePageResponse):
  GenApi.ProfileQuery{number} = query
  display(context, fragment, username, number, False{})
