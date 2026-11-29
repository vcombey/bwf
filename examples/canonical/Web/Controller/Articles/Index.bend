import Base
import ../../../Application/FeedPages.bend as Pages
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../Application/Journal.bend as Journal
import ../../View/Feed.bsx as Feed
import ../../View/Home.bsx as View

def rendered(rows: Sql.Outcome(List<&2, Journal.Article>), tags: Sql.Outcome(List<&2, String>), signed: Bool, label: String, pages: Pages.Feed, page: U32) -> Api.FeedResponse:
  match rows tags:
    case Done{items} Done{topics}: Api.Feed200{"Bwf / Journal", View.page(items, topics, signed, label, pages, page)}
    case _ _: Api.Feed500{"Request failed"}

def feed_response(fragment: Bool, rows: Sql.Outcome(List<&2, Journal.Article>), database: String, signed: Bool, label: String, pages: Pages.Feed, page: U32) -> IO(Api.FeedResponse):
  match fragment:
    case True{}:
      match rows:
        case Done{items}: IO.pure(Api.FeedResponse, Api.Feed200Fragment{Feed.list(items, signed, pages, page)})
        case Fail{_}: IO.pure(Api.FeedResponse, Api.Feed500{"Request failed"})
    case False{}:
      do IO<Api.FeedResponse>:
        tags <- sql(database) """
          SELECT COALESCE(tag, '') FROM articles CROSS JOIN LATERAL unnest(tags) AS tag
          WHERE tag <> '' GROUP BY tag ORDER BY count(*) DESC, tag LIMIT 40
        """
        return rendered(rows, tags, signed, label, pages, page)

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
  do IO<Api.FeedResponse>:
    rows : Sql.Outcome(List<&2, Journal.Article>) <- Journal.list_articles(database, viewer, Journal.Filter{tag, "", "", following, Journal.offset_of(page)})
    feed_response(fragment, rows, database, signed, label, Pages.Home{selected_tag, selected_feed}, page)

def action(visitor: Contract.Visitor, fragment: Bool, query: Api.HomeQuery) -> IO(Api.FeedResponse):
  Contract.Visitor{config, user} = visitor
  display(Controller.database(config), Text.value_or(user, ""), fragment, query)
