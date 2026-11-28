import Base
import ./Journal.openapi.yaml as Api

type Feed is Data:
  Home{tag: Maybe<&2, String>, feed: Maybe<&2, Api.FeedFilter>}
  Profile{username: Api.Username, favorites: Bool}

def number(page: Maybe<&2, Api.PageNumber>) -> U32:
  match page:
    case None{}: 0
    case Some{Api.PageNumber{n, _}}: n

def url(feed: Feed, n: Api.PageNumber) -> String:
  match feed:
    case Home{tag, filter}: Api.url_home(tag, filter, Some{n})
    case Profile{username, True{}}: Api.url_profileFavorites(username, Some{n})
    case Profile{username, False{}}: Api.url_profile(username, Some{n})
