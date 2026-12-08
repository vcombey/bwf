import Base
import ../../../../openapi.yaml as Api
import Bwf.Controller as Controller
import ../get.bend as Show

def action(context: Controller.Context, fragment: Bool, username: Api.Username, query: Api.ProfileFavoritesQuery) -> IO(Api.ProfilePageResponse):
  Api.ProfileFavoritesQuery{number} = query
  Show.display(context, fragment, username, number, True{})
