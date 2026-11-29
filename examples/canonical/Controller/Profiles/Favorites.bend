import Base
import ../../openapi.yaml as Api
import Bwf.Controller as Controller
import Bwf.RefreshPolicy as Refresh
import ./Show.bend as Show

def watch(context: Controller.Context, fragment: Bool, username: Api.Username, query: Api.ProfileFavoritesQuery) -> Refresh.Policy:
  Show.refresh_policy(fragment)

def action(context: Controller.Context, fragment: Bool, username: Api.Username, query: Api.ProfileFavoritesQuery) -> IO(Api.ProfilePageResponse):
  Api.ProfileFavoritesQuery{number} = query
  Show.display(context, fragment, username, number, True{})
