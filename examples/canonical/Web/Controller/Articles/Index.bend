import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../Responses.bend as Responses
import ../../View/Feed.bsx as Feed
import ../../View/Home.bsx as View

def rendered(+destination: Api.Destination, rows: Sql.Outcome(List<&2, Api.ArticleView>), tags: Sql.Outcome(List<&2, String>), signed: Bool, label: String, page: U32) -> Api.FeedResponse:
  match rows tags:
    case Done{items} Done{topics}: Api.Feed200{"Bwf / Journal", View.page(destination, items, topics, signed, label, page)}
    case _ _: Api.Feed500{"Request failed"}

def feed_response(+destination: Api.Destination, fragment: Bool, rows: Sql.Outcome(List<&2, Api.ArticleView>), database: String, signed: Bool, label: String, page: U32) -> IO(Api.FeedResponse):
  match fragment:
    case True{}:
      match rows:
        case Done{items}: IO.pure(Api.FeedResponse, Api.Feed200Fragment{Feed.list(destination, items, signed, page)})
        case Fail{_}: IO.pure(Api.FeedResponse, Api.Feed500{"Request failed"})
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

def display(+database: String, +viewer: String, fragment: Bool, query: Api.HomeQuery) -> IO(Api.FeedResponse):
  Api.HomeQuery{+topic, feed, number} = query
  page_number = Maybe.map(&2, Api.PageNumber, U32, \{Api.PageNumber: n => _ => n}, number)
  +page = Maybe.default(&2, U32, page_number, 0)
  +tag = Text.value_or(topic, "")
  +signed = Bool.not(String.is_empty(viewer))
  +following = signed && is_following(feed)
  selected_tag = Text.choose(Maybe<&2, String>, following, None{}, topic)
  selected_feed = Text.choose(Maybe<&2, Api.FeedFilter>, following, Some{Api.Following{}}, None{})
  label = Text.choose(String, following || String.is_empty(tag), "", "#" ++ tag)
  offset = {Sql.Integer{U32.show(U32.mul(page, 10))} : Sql.Integer}
  do IO<Api.FeedResponse>:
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
      WHERE (${tag}::text = '' OR a.tags @> ARRAY[${tag}::text])
        AND (NOT ${following}::boolean OR EXISTS (
          SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}))
      ORDER BY a.created_at DESC, a.id DESC LIMIT 11 OFFSET ${offset}::bigint
    """
    feed_response(Api.target_home(selected_tag, selected_feed, None{}),
      fragment, Responses.article_rows(rows), database, signed, label, page)

def action(visitor: Contract.Visitor, fragment: Bool, query: Api.HomeQuery) -> IO(Api.FeedResponse):
  Contract.Visitor{config, user} = visitor
  display(Controller.database(config), Text.value_or(user, ""), fragment, query)
