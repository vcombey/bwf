import Base
import ../../../Application/FeedPages.bend as Pages
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../Application/Journal.bend as Journal
import ../../View/Home.bsx as View

def rendered(rows: Sql.Outcome(List<&2, Journal.Entry>), tags: Sql.Outcome(List<&2, String>), signed: Bool, label: String, pages: Pages.Feed, page: U32) -> Api.FeedResponse:
  match rows tags:
    case Done{items} Done{topics}: Api.Feed200{"Bwf / Journal", View.page(items, topics, signed, label, pages, page)}
    case _ _: Api.Feed500{"Request failed"}

def is_following(feed: Maybe<&2, Api.FeedFilter>) -> Bool:
  match feed:
    case Some{Api.Following{}}: True{}
    case None{}: False{}

def display(+database: String, +viewer: String, query: Api.HomeQuery) -> IO(Api.FeedResponse):
  Api.HomeQuery{+topic, feed, number} = query
  +page = Pages.number(number)
  +tag = Text.value_or(topic, "")
  +signed = Bool.not(String.is_empty(viewer))
  +following = signed && is_following(feed)
  selected_tag = Text.choose(Maybe<&2, String>, following, None{}, topic)
  selected_feed = Text.choose(Maybe<&2, Api.FeedFilter>, following, Some{Api.Following{}}, None{})
  label = Text.choose(String, following || String.is_empty(tag), "", "#" ++ tag)
  do IO<Api.FeedResponse>:
    rows : Sql.Outcome(List<&2, Journal.Entry>) <- Journal.entries(database, viewer, Journal.Filter{tag, "", "", following, Journal.offset_of(page)})
    tags <- sql(database) """
      SELECT COALESCE(tag, '') FROM articles CROSS JOIN LATERAL unnest(tags) AS tag
      WHERE tag <> '' GROUP BY tag ORDER BY count(*) DESC, tag LIMIT 40
    """
    return rendered(rows, tags, signed, label, Pages.Home{selected_tag, selected_feed}, page)

def action(visitor: Contract.Visitor, query: Api.HomeQuery) -> IO(Api.FeedResponse):
  Contract.Visitor{config, user} = visitor
  display(Controller.database(config), Text.value_or(user, ""), query)
