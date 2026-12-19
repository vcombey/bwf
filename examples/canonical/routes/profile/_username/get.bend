import Base
import ../../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/AutoRefresh.bend as Live
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Session.bend as Session
import bend-web-framework@0.1.2.0/RefreshPolicy.bend as Refresh
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Text.bend as Text

import ../../../Model/Account/Following.bend as Following
import ../../../components/Feed.bend as Feed

def avatar(+image: String) -> Html.Html:
  Text.choose(Html.Html, String.starts_with(image, "https://") || String.starts_with(image, "http://"),
    <ui-avatar data-slot="avatar" aria-hidden="true">
      <img data-slot="avatar-image" src={image} alt="" referrerpolicy="no-referrer" />
    </ui-avatar>, <></>)

def profile_page(+source: Feed.Source, +username: Gen.Username, profile: Gen.Profile, rows: List<&2, Gen.ArticleSummary>, +signed_in: Bool, page: U32) -> Html.Html:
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
    {Feed.list(source, rows, signed_in, page)}
  </>

type View is Data:
  Page{body: Html.Html}
  Fragment{body: Html.Html}
  Unchanged{}
  Missing{}
  Failed{}

def rendered(fragment: Bool, +username: Gen.Username, items: List<&2, Gen.ArticleSummary>, profile: Gen.Profile, viewer: Maybe<&2, Gen.UserId>, favorites: Bool, page: U32) -> View:
  match fragment:
    case True{}: Fragment{Feed.list(Feed.Profile{username, favorites}, items, Maybe.is_some(&2, Gen.UserId, viewer), page)}
    case False{}: Page{profile_page(Feed.Profile{username, favorites}, username, profile, items, Maybe.is_some(&2, Gen.UserId, viewer), page)}

def follows_profile(key: Gen.Follow, row: Gen.Follow) -> Bool:
  Gen.Follow{viewer, profile} = key
  +follow = row
  Following.belongs_to_viewer(Some{viewer}, follow) && Following.same_user(profile, Gen.Follow.followed(follow))

def published_by(profile: Gen.UserId, article: Gen.Article) -> Bool:
  Following.same_user(profile, Gen.Article.author_id(article))

def profile_changed(profile: Gen.UserId, user: Gen.User) -> Bool:
  Following.same_user(profile, Gen.User.id(user))

# New articles enter this tab through an article_favorites change.
def existing_article_changed(articles: Gen.change_list(Gen.table.Article{})) -> Bool:
  match articles:
    case Nil{}: False{}
    case Refresh.Insert{_} <> rest: existing_article_changed(rest)
    case _ <> _: True{}

def feed_changed(+profile: Gen.UserId, favorites: Bool, articles: Gen.change_list(Gen.table.Article{}),
  users: Gen.change_list(Gen.table.User{})) -> Bool:
  match favorites users:
    case True{} Nil{}: existing_article_changed(articles)
    case True{} _ <> _: True{}
    case False{} changes:
      Gen.any_change(~Gen.table.Article{}, ~Gen.UserId, ~published_by, profile, articles) ||
        Gen.any_change(~Gen.table.User{}, ~Gen.UserId, ~profile_changed, profile, changes)

def should_refresh(+profile: Gen.UserId, favorites: Bool, viewer: Maybe<&2, Gen.UserId>,
  follows: Gen.change_list(Gen.table.Follow{}), articles: Gen.change_list(Gen.table.Article{}),
  stars: Gen.change_list(Gen.table.ArticleFavorite{}), users: Gen.change_list(Gen.table.User{})) -> Bool:
  match viewer stars:
    case _ _ <> _: True{}
    case None{} Nil{}: feed_changed(profile, favorites, articles, users)
    case Some{user} Nil{}:
      Gen.any_change(~Gen.table.Follow{}, ~Gen.Follow, ~follows_profile, Gen.Follow{user, profile}, follows) ||
        feed_changed(profile, favorites, articles, users)

def profile_filter(viewer: Maybe<&2, Gen.UserId>, profile: Gen.UserId, favorites: Bool) -> Refresh.Filter:
  match viewer:
    case Some{user}:
      Gen.watch_lists([Gen.table.Follow{}, Gen.table.Article{}, Gen.table.ArticleFavorite{}, Gen.table.User{}],
        should_refresh(profile, favorites, Some{user}))
    case None{}:
      Gen.watch_lists([Gen.table.Article{}, Gen.table.ArticleFavorite{}, Gen.table.User{}],
        should_refresh(profile, favorites, None{}, []))

def load(+viewer: Maybe<&2, Gen.UserId>, fragment: Bool, username: Gen.Username, number: Maybe<&2, Gen.PageNumber>, +favorites: Bool, +profile: Gen.UserId, person: Gen.Profile) -> IO(View):
  +page = Feed.page_index(number)
  offset = {Sql.Integer{U32.show(U32.mul(page, 10))} : Sql.Integer}
  Action.run(View, do Action.Task<View, View>:
    rows : List<&2, Gen.ArticleSummary> <- Action.attempt(View, List<&2, Gen.ArticleSummary>, sql as Gen.ArticleSummary """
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
        (NOT ${favorites}::boolean AND a.author_id = ${profile})
        OR (
          ${favorites}::boolean
          AND EXISTS (
            SELECT
            FROM article_favorites f
            WHERE f.article_id = a.id AND f.user_id = ${profile}
          )
        )
      ORDER BY a.created_at DESC, a.id DESC
      LIMIT 11 OFFSET ${offset}::bigint
    """, Failed{})
    return rendered(fragment, username, rows, person, viewer, favorites, page))

type ProfileRow is Data:
  ProfileRow{id: Gen.UserId, bio: String, image: String, following: Bool, owner: Bool}

def show(+viewer: Maybe<&2, Gen.UserId>, +fragment: Bool, +username: Gen.Username, number: Maybe<&2, Gen.PageNumber>, +favorites: Bool, row: ProfileRow) -> Action.Task<View, View>:
  ProfileRow{+id, bio, image, following, owner} = row
  person = {Gen.Profile{username, bio, image, following, owner} : Gen.Profile}
  header_viewer = Text.choose(Maybe<&2, Gen.UserId>, fragment, None{}, viewer)
  Action.Task{do IO<Result<&1, &1, View, View>>:
    reply : View <- Live.autoRefreshWith(View, profile_filter(header_viewer, id, favorites), Unchanged{},
      load(viewer, fragment, username, number, favorites, id, person))
    return Done{reply}}

def read_profile(+viewer: Maybe<&2, Gen.UserId>, fragment: Bool, +username: Gen.Username, number: Maybe<&2, Gen.PageNumber>, favorites: Bool) -> IO(View):
  Action.run(View, do Action.Task<View, View>:
    row : ProfileRow <- Action.require(View, ProfileRow, sql as ProfileRow """
      SELECT
        u.id,
        COALESCE(u.bio, '') AS bio,
        COALESCE(u.image, '') AS image,
        EXISTS (
          SELECT FROM follows f WHERE f.followed = u.id AND f.follower = ${viewer}
        ) AS following,
        COALESCE(u.id = ${viewer}, false) AS owner
      FROM users u
      WHERE u.username = ${username}
      LIMIT 1
    """, Missing{}, Failed{})
    show(viewer, fragment, username, number, favorites, row))

def display(context: Controller.Context, fragment: Bool, username: Gen.Username, number: Maybe<&2, Gen.PageNumber>, favorites: Bool) -> IO(View):
  Controller.Context{_, session} = context
  read_profile(Session.user_id(session), fragment, username, number, favorites)

def respond(view: View) -> Gen.ProfileResponse:
  match view:
    case Page{body}: Gen.Profile200{body}
    case Fragment{body}: Gen.Profile200Fragment{body}
    case Unchanged{}: Gen.ProfileUnchanged{}
    case Missing{}: Gen.Profile404{}
    case Failed{}: Gen.Profile500{}

def action(context: Controller.Context, fragment: Bool, username: Gen.Username, query: Gen.ProfileQuery) -> IO(Gen.ProfileResponse):
  Gen.ProfileQuery{number} = query
  do IO<Gen.ProfileResponse>:
    view : View <- display(context, fragment, username, number, False{})
    return respond(view)
