import Base
import ../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/AutoRefresh.bend as Live
import bend-web-framework@0.1.0.0/Contract.bend as Contract
import bend-web-framework@0.1.0.0/Html.bend as Html
import bend-web-framework@0.1.0.0/Sql.bend as Sql
import bend-web-framework@0.1.0.0/Text.bend as Text

import ../Model/Account/Following.bend as Following
import ../Model/Account/Identity.bend as Identity
import ./Feed.bend as Feed

def feed_link(signed_in: Bool) -> Html.Html:
  match signed_in:
    case True{}:
      feed = {Some{GenApi.Following{}} : Maybe<&2, GenApi.FeedFilter>}
      <ui-button><a data-slot="button" href={url("/?{feed}")}>Following</a></ui-button>
    case False{}: <></>

def home_page(+destination: GenApi.Destination, rows: List<&2, GenApi.ArticleView>, tags: List<&2, String>, +signed_in: Bool, active: String, page: U32) -> Html.Html:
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
        {Feed.list(destination, rows, signed_in, page)}
      </section>
      <aside class="grid gap-2">
        <header><h2 class="text-lg font-semibold">Popular tags</h2></header>
        <div class="flex flex-wrap gap-2">{Feed.tag_links(tags)}</div>
      </aside>
    </div>
  </>

def rendered(+destination: GenApi.Destination, rows: Sql.Outcome(List<&2, GenApi.ArticleView>), tags: Sql.Outcome(List<&2, String>), signed: Bool, label: String, page: U32) -> GenApi.FeedResponse:
  match rows tags:
    case Done{items} Done{topics}: GenApi.Feed200{home_page(destination, items, topics, signed, label, page)}
    case _ _: GenApi.Feed500{"Request failed"}

def feed_response(+destination: GenApi.Destination, fragment: Bool, rows: Sql.Outcome(List<&2, GenApi.ArticleView>), signed: Bool, label: String, page: U32) -> IO(GenApi.FeedResponse):
  match fragment:
    case True{}:
      match rows:
        case Done{items}:
          do IO<GenApi.FeedResponse>:
            return GenApi.Feed200Fragment{Feed.list(destination, items, signed, page)}
        case Fail{_}:
          do IO<GenApi.FeedResponse>:
            return GenApi.Feed500{"Request failed"}
    case False{}:
      do IO<GenApi.FeedResponse>:
        tags <- sql """
          SELECT COALESCE(tag, '') FROM articles CROSS JOIN LATERAL unnest(tags) AS tag
          WHERE tag <> '' GROUP BY tag ORDER BY count(*) DESC, tag LIMIT 40
        """
        return rendered(destination, rows, tags, signed, label, page)

def is_following(feed: Maybe<&2, GenApi.FeedFilter>) -> Bool:
  match feed:
    case Some{GenApi.Following{}}: True{}
    case None{}: False{}

def display(+viewer: Maybe<&2, Sql.Id<"users">>, fragment: Bool, query: GenApi.HomeQuery) -> IO(GenApi.FeedResponse):
  GenApi.HomeQuery{+topic, feed, number} = query
  page_number = Maybe.map(&2, GenApi.PageNumber, U32, \{GenApi.PageNumber: n => _ => n}, number)
  +page = Maybe.default(&2, U32, page_number, 0)
  +tag = Text.value_or(topic, "")
  +signed = Maybe.is_some(&2, Sql.Id<"users">, viewer)
  +following = signed && is_following(feed)
  selected_tag = Text.choose(Maybe<&2, String>, following, None{}, topic)
  selected_feed = Text.choose(Maybe<&2, GenApi.FeedFilter>, following, Some{GenApi.Following{}}, None{})
  label = Text.choose(String, following || String.is_empty(tag), "", "#" ++ tag)
  offset = {Sql.Integer{U32.show(U32.mul(page, 10))} : Sql.Integer}
  do IO<GenApi.FeedResponse>:
    rows <- sql as GenApi.ArticleView """
      SELECT a.slug AS "article.slug", a.title AS "article.title", a.description AS "article.description",
        ''::text AS "article.body", u.username AS "article.author.username",
        EXISTS (SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}) AS "article.author.following",
        COALESCE(array_remove(a.tags, NULL::text), '{}'::text[]) AS "article.tagList",
        COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS "article.favoritesCount",
        EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}) AS "article.favorited",
        COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published, false AS owner
      FROM articles a JOIN users u ON u.id = a.author_id
      WHERE (${tag}::text = '' OR a.tags @> ARRAY[${tag}::text])
        AND (NOT ${following}::boolean OR EXISTS (
          SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}))
      ORDER BY a.created_at DESC, a.id DESC LIMIT 11 OFFSET ${offset}::bigint
    """
    feed_response(GenApi.target_home(selected_tag, selected_feed, None{}),
      fragment, rows, signed, label, page)

def action(visitor: Contract.Visitor, fragment: Bool, query: GenApi.HomeQuery) -> IO(GenApi.FeedResponse):
  Contract.Visitor{_, user} = visitor
  +viewer = Identity.viewer(user)
  Live.autoRefreshWith(GenApi.FeedResponse, Following.refresh_filter(viewer), GenApi.FeedUnchanged{},
    display(viewer, fragment, query))
