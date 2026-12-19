import Base
import ../../Gen/Types.bend as Gen
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/AutoRefresh.bend as Live
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import ../../components/Feed.bend as Feed
import ../get.bend as Home

def display(viewer: Maybe<&2, Gen.UserId>, selected: Home.Selection) -> Action.Task<Gen.FeedResponse>:
  Home.Selection{source, tag, following, signed, +page} = selected
  do Action.Task:
    rows : List<&2, Gen.ArticleSummary> <- Gen.attempt_Feed(List<&2, Gen.ArticleSummary>, Home.articles(viewer, tag, following, page))
    return Gen.Feed200{Feed.list(source, rows, signed, page)}

def action(visitor: Contract.Visitor, input: Gen.FeedQuery) -> IO(Gen.FeedResponse):
  Contract.Visitor{_, +viewer} = visitor
  Gen.FeedQuery{topic, feed, page} = input
  +query = {Gen.HomeQuery{topic, feed, page} : Gen.HomeQuery}
  Live.autoRefreshWith(Gen.FeedResponse, Home.home_filter(viewer, False{}, query), Gen.FeedUnchanged{},
    display(viewer, Home.selection(viewer, query)))
