import Base
import ../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Text as Text
import ../../Model/Account/Identity.bend as Identity
import Bwf.Sql as Sql
import Bwf.Controller as Controller
import Bwf.RefreshPolicy as Refresh
import Bwf.AutoRefresh as Live
import ../../View/Feed.bsx as Feed
import ../../View/Home.bsx as View

def rendered(+destination: Api.Destination, rows: Sql.Outcome(List<&2, Api.ArticleView>), tags: Sql.Outcome(List<&2, String>), signed: Bool, label: String, page: U32) -> Api.FeedResponse:
  match rows tags:
    case Done{items} Done{topics}: Api.Feed200{View.page(destination, items, topics, signed, label, page)}
    case _ _: Api.Feed500{"Request failed"}

def feed_response(+destination: Api.Destination, fragment: Bool, rows: Sql.Outcome(List<&2, Api.ArticleView>), database: String, signed: Bool, label: String, page: U32) -> IO(Api.FeedResponse):
  match fragment:
    case True{}:
      match rows:
        case Done{items}:
          do IO<Api.FeedResponse>:
            return Api.Feed200Fragment{Feed.list(destination, items, signed, page)}
        case Fail{_}:
          do IO<Api.FeedResponse>:
            return Api.Feed500{"Request failed"}
    case False{}:
      do IO<Api.FeedResponse>:
        tags <- sql(database) """
          SELECT COALESCE(tag, '') FROM articles CROSS JOIN LATERAL unnest(tags) AS tag
          WHERE tag <> '' GROUP BY tag ORDER BY count(*) DESC, tag LIMIT 40
        """
        return rendered(destination, rows, tags, signed, label, page)

def is_following(feed: Maybe<&2, Api.FeedFilter>) -> Bool:
  match feed:
    case Some{Api.Following{}}: True{}
    case None{}: False{}

def display(+database: String, +viewer: Maybe<&2, Sql.Id<"users">>, fragment: Bool, query: Api.HomeQuery) -> IO(Api.FeedResponse):
  Api.HomeQuery{+topic, feed, number} = query
  page_number = Maybe.map(&2, Api.PageNumber, U32, \{Api.PageNumber: n => _ => n}, number)
  +page = Maybe.default(&2, U32, page_number, 0)
  +tag = Text.value_or(topic, "")
  +signed = Maybe.is_some(&2, Sql.Id<"users">, viewer)
  +following = signed && is_following(feed)
  selected_tag = Text.choose(Maybe<&2, String>, following, None{}, topic)
  selected_feed = Text.choose(Maybe<&2, Api.FeedFilter>, following, Some{Api.Following{}}, None{})
  label = Text.choose(String, following || String.is_empty(tag), "", "#" ++ tag)
  offset = {Sql.Integer{U32.show(U32.mul(page, 10))} : Sql.Integer}
  do IO<Api.FeedResponse>:
    rows <- sql(database) as Api.ArticleView """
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
    feed_response(Api.target_home(selected_tag, selected_feed, None{}),
      fragment, rows, database, signed, label, page)

def action(visitor: Contract.Visitor, fragment: Bool, query: Api.HomeQuery) -> IO(Api.FeedResponse):
  Contract.Visitor{config, user} = visitor
  Live.autoRefreshWith(Api.FeedResponse, Refresh.all_changes(_ => True{}), Api.FeedUnchanged{},
    display(Controller.database(config), Identity.viewer(user), fragment, query))
