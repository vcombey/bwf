import Base
import ../../../../Gen/Types.bend as Gen
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/AutoRefresh.bend as Live
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Session.bend as Session
import ../../../../components/Feed.bend as Feed
import ../get.bend as Show

def display(+viewer: Maybe<&2, Gen.UserId>, username: Gen.Username, +favorites: Bool, id: Gen.UserId, +page: U32) -> Action.Task<Gen.ProfileFeedResponse>:
  do Action.Task:
    rows : List<&2, Gen.ArticleSummary> <- Gen.attempt_ProfileFeed(List<&2, Gen.ArticleSummary>, Show.articles(viewer, favorites, id, page))
    return Gen.ProfileFeed200{Feed.list(Feed.Profile{username, favorites}, rows, Maybe.is_some(&2, Gen.UserId, viewer), page)}

def action(context: Controller.Context, name: Gen.Username, query: Gen.ProfileFeedQuery) -> Action.Task<Gen.ProfileFeedResponse>:
  Controller.Context{_, session} = context
  Gen.ProfileFeedQuery{number, starred} = query
  +username = name
  +favorites = Maybe.default(&2, Bool, starred, False{})
  -R = Gen.ProfileFeedResponse
  do Action.Task:
    id <- sql """
      SELECT id FROM users WHERE username = ${username} LIMIT 1
    """
    Action.Task{do IO<Result<&1, &1, R, R>>:
      +profile : Gen.UserId = id
      reply : R <- Live.autoRefreshWith(R, Show.profile_filter(None{}, profile, favorites), Gen.ProfileFeedUnchanged{},
        display(Session.user_id(session), username, favorites, profile, Feed.page_index(number)))
      return Done{reply}}
