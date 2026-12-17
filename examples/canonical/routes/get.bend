import Base
import ../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/AutoRefresh.bend as Live
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/RefreshPolicy.bend as Refresh
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Text.bend as Text

import ../Model/Account/Following.bend as Following
import ../components/Feed.bend as Feed

def feed_link(signed_in: Bool) -> Html.Html:
  match signed_in:
    case True{}:
      feed = {Some{Gen.Following{}} : Maybe<&2, Gen.FeedFilter>}
      <ui-button><a data-slot="button" href={url("/?{feed}")}>Following</a></ui-button>
    case False{}: <></>

def home_page(+source: Feed.Source, rows: List<&2, Gen.ArticleSummary>, tags: List<&2, String>, +signed_in: Bool, active: String, page: U32) -> Html.Html:
  <>
    <header class="grid gap-2">
      <h1 class="text-3xl font-semibold">Journal</h1>
      <p>Read, write, and follow the people whose stories you want to keep up with.</p>
    </header>
    <div class="grid items-start gap-6 md:grid-cols-[minmax(0,1fr)_12rem]">
      <section>
        <nav class="flex flex-wrap items-center gap-2" aria-label="Article feeds">
          <ui-button><a data-slot="button" href={url("/")}>Global feed</a></ui-button>
          {feed_link(signed_in)}
          <strong class="empty:hidden">{active}</strong>
        </nav>
        {Feed.list(source, rows, signed_in, page)}
      </section>
      <aside class="grid gap-2">
        <header><h2 class="text-lg font-semibold">Popular tags</h2></header>
        <div class="flex flex-wrap gap-2">{Feed.tag_links(tags)}</div>
      </aside>
    </div>
  </>

def feed_response(source: Feed.Source, fragment: Bool, rows: List<&2, Gen.ArticleSummary>, signed: Bool, label: String, page: U32) -> Action.Task<Gen.FeedResponse, Gen.FeedResponse>:
  match fragment:
    case True{}:
      do Action.Task<Gen.FeedResponse, Gen.FeedResponse>:
        return Gen.Feed200Fragment{Feed.list(source, rows, signed, page)}
    case False{}:
      do Action.Task<Gen.FeedResponse, Gen.FeedResponse>:
        tags <- sql """
          SELECT COALESCE(tag, '')
          FROM articles
          CROSS JOIN LATERAL unnest(tags) AS tag
          WHERE tag <> ''
          GROUP BY tag
          ORDER BY count(*) DESC, tag
          LIMIT 40
        """
        return Gen.Feed200{home_page(source, rows, tags, signed, label, page)}

def is_following(feed: Maybe<&2, Gen.FeedFilter>) -> Bool:
  match feed:
    case Some{Gen.Following{}}: True{}
    case None{}: False{}

def display(+viewer: Maybe<&2, Gen.UserId>, fragment: Bool, query: Gen.HomeQuery) -> Action.Task<Gen.FeedResponse>:
  Gen.HomeQuery{+topic, feed, number} = query
  +page = Feed.page_index(number)
  +tag = Text.value_or(topic, "")
  filter_tag = {Gen.ArticleTags{tag} : Gen.ArticleTags}
  +signed = Maybe.is_some(&2, Gen.UserId, viewer)
  +following = signed && is_following(feed)
  selected_feed = Text.choose(Maybe<&2, Gen.FeedFilter>, following, Some{Gen.Following{}}, None{})
  label = Text.choose(String, String.is_empty(tag), "", "#" ++ tag)
  offset = {Sql.Integer{U32.show(U32.mul(page, 10))} : Sql.Integer}
  do Action.Task:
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
        (${tag}::text = '' OR a.tags @> ARRAY[${filter_tag}::text])
        AND (
          NOT ${following}::boolean
          OR EXISTS (
            SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}
          )
        )
      ORDER BY a.created_at DESC, a.id DESC
      LIMIT 11 OFFSET ${offset}::bigint
    """
    feed_response(Feed.Home{topic, selected_feed},
      fragment, rows, signed, label, page)

def same_tag(left: Maybe<&2, Gen.ArticleTags>, right: Maybe<&2, Gen.ArticleTags>) -> Bool:
  match left right:
    case None{} None{}: True{}
    case Some{Gen.ArticleTags{a}} Some{Gen.ArticleTags{b}}: String.eq(a, b)
    case _ _: False{}

def matches_topic(topic: String, article: Gen.Article) -> Bool:
  +tag = topic
  String.is_empty(tag) || List.contains(~Maybe<&2, Gen.ArticleTags>, ~same_tag,
    Gen.Article.tags(article), Some{Gen.ArticleTags{tag}})

def same_tags(before: List<&2, Maybe<&2, Gen.ArticleTags>>, after: List<&2, Maybe<&2, Gen.ArticleTags>>) -> Bool:
  match before after:
    case Nil{} Nil{}: True{}
    case a <> xs b <> ys: same_tag(a, b) && same_tags(xs, ys)
    case _ _: False{}

# Popular tags are computed across all articles, even on a filtered feed.
def tags_changed(articles: Gen.change_list(Gen.table.Article{})) -> Bool:
  match articles:
    case Nil{}: False{}
    case Refresh.Insert{a} <> rest: Bool.not(same_tags([], Gen.Article.tags(a))) || tags_changed(rest)
    case Refresh.Delete{a} <> rest: Bool.not(same_tags(Gen.Article.tags(a), [])) || tags_changed(rest)
    case Refresh.Update{a, b} <> rest: Bool.not(same_tags(Gen.Article.tags(a), Gen.Article.tags(b))) || tags_changed(rest)

def should_refresh(tag: String, fragment: Bool, viewer: Maybe<&2, Gen.UserId>, follows: Gen.change_list(Gen.table.Follow{}),
  changes: Gen.change_list(Gen.table.Article{}), favorites: Gen.change_list(Gen.table.ArticleFavorite{}),
  users: Gen.change_list(Gen.table.User{})) -> Bool:
  match favorites users:
    case Nil{} Nil{}:
      +articles = changes
      Gen.any_change(~Gen.table.Follow{}, ~Maybe<&2, Gen.UserId>, ~Following.belongs_to_viewer, viewer, follows) ||
        Gen.any_change(~Gen.table.Article{}, ~String, ~matches_topic, tag, articles) ||
        (Bool.not(fragment) && tags_changed(articles))
    case _ _: True{}

def home_filter(viewer: Maybe<&2, Gen.UserId>, fragment: Bool, query: Gen.HomeQuery) -> Refresh.Filter:
  match viewer query:
    case Some{user} Gen.HomeQuery{topic, Some{Gen.Following{}}, _}:
      Gen.watch_lists([Gen.table.Follow{}, Gen.table.Article{}, Gen.table.ArticleFavorite{}, Gen.table.User{}],
        should_refresh(Text.value_or(topic, ""), fragment, Some{user}))
    case _ Gen.HomeQuery{topic, _, _}:
      Gen.watch_lists([Gen.table.Article{}, Gen.table.ArticleFavorite{}, Gen.table.User{}],
        should_refresh(Text.value_or(topic, ""), fragment, None{}, []))

def action(visitor: Contract.Visitor, partial: Bool, input: Gen.HomeQuery) -> IO(Gen.FeedResponse):
  Contract.Visitor{_, +viewer} = visitor
  +fragment = partial
  +query = input
  Live.autoRefreshWith(Gen.FeedResponse, home_filter(viewer, fragment, query), Gen.FeedUnchanged{},
    display(viewer, fragment, query))
