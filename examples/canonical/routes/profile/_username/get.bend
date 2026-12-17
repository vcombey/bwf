import Base
import ../../../Gen.bend as Gen

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/AutoRefresh.bend as Live
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Session.bend as Session
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Text.bend as Text

import ../../../Model/Account/Following.bend as Following
import ../../../components/Feed.bend as Feed

def avatar(+image: String) -> Html.Html:
  Text.choose(Html.Html, String.starts_with(image, "https://") || String.starts_with(image, "http://"),
    <ui-avatar data-slot="avatar" aria-hidden="true">
      <img data-slot="avatar-image" src={image} alt="" referrerpolicy="no-referrer" />
    </ui-avatar>, <></>)

def profile_page(+destination: Gen.Destination, +username: Gen.Username, profile: Gen.Profile, rows: List<&2, Gen.ArticleSummary>, +signed_in: Bool, page: U32) -> Html.Html:
  Gen.Profile{Gen.Username{name, _}, bio, image, following, owner} = profile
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
      <ui-button>
        <a data-slot="button" href={url("/profile/{username}/favorites")}>Favorited articles</a>
      </ui-button>
    </nav>
    {Feed.list(destination, rows, signed_in, page)}
  </>

def feed_destination(favorites: Bool, username: Gen.Username) -> Gen.Destination:
  match favorites:
    case True{}: Gen.target_profileFavorites(username, None{})
    case False{}: Gen.target_profile(username, None{})

def rendered(fragment: Bool, +username: Gen.Username, items: List<&2, Gen.ArticleSummary>, profile: Gen.Profile, viewer: Maybe<&2, Gen.UserId>, favorites: Bool, page: U32) -> Gen.ProfilePageResponse:
  match fragment:
    case True{}: Gen.ProfilePage200Fragment{Feed.list(feed_destination(favorites, username), items, Maybe.is_some(&2, Gen.UserId, viewer), page)}
    case False{}: Gen.ProfilePage200{profile_page(feed_destination(favorites, username), username, profile, items, Maybe.is_some(&2, Gen.UserId, viewer), page)}

def load(+viewer: Maybe<&2, Gen.UserId>, fragment: Bool, +username: Gen.Username, number: Maybe<&2, Gen.PageNumber>, +favorites: Bool) -> Action.Task<Gen.ProfilePageResponse>:
  +page = Feed.page_index(number)
  offset = {Sql.Integer{U32.show(U32.mul(page, 10))} : Sql.Integer}
  do Action.Task:
    person <- sql as Gen.Profile """
      SELECT
        u.username,
        COALESCE(u.bio, '') AS bio,
        COALESCE(u.image, '') AS image,
        EXISTS (
          SELECT FROM follows f WHERE f.followed = u.id AND f.follower = ${viewer}
        ) AS following,
        COALESCE(u.id = ${viewer}, false) AS owner
      FROM users u
      WHERE u.username = ${username}
      LIMIT 1
    """
    rows <- sql as Gen.ArticleSummary """
      SELECT
        a.slug,
        a.title,
        a.description,
        u.username,
        COALESCE(array_remove(a.tags, NULL::text), '{}'::text[]) AS tags,
        COALESCE(
          (SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id),
          0
        ) AS "favoritesCount",
        EXISTS (
          SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}
        ) AS favorited,
        COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published
      FROM articles a
      JOIN users u ON u.id = a.author_id
      WHERE
        (NOT ${favorites}::boolean AND u.username = ${username})
        OR (
          ${favorites}::boolean
          AND EXISTS (
            SELECT
            FROM article_favorites f
            JOIN users fan ON fan.id = f.user_id
            WHERE f.article_id = a.id AND fan.username = ${username}
          )
        )
      ORDER BY a.created_at DESC, a.id DESC
      LIMIT 11 OFFSET ${offset}::bigint
    """
    return rendered(fragment, username, rows, person, viewer, favorites, page)

def display(context: Controller.Context, fragment: Bool, username: Gen.Username, number: Maybe<&2, Gen.PageNumber>, favorites: Bool) -> IO(Gen.ProfilePageResponse):
  Controller.Context{_, session} = context
  +viewer = Session.user_id(session)
  Live.autoRefreshWith(Gen.ProfilePageResponse, Following.refresh_filter(viewer), Gen.ProfilePageUnchanged{},
    load(viewer, fragment, username, number, favorites))

def action(context: Controller.Context, fragment: Bool, username: Gen.Username, query: Gen.ProfileQuery) -> IO(Gen.ProfilePageResponse):
  Gen.ProfileQuery{number} = query
  display(context, fragment, username, number, False{})
