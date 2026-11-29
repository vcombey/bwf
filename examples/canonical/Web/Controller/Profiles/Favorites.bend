import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Controller.bend as Controller
import ./Show.bend as Show

def action(context: Controller.Context, fragment: Bool, username: Api.Username, query: Api.ProfileFavoritesQuery) -> IO(Api.ProfilePageResponse):
  Api.ProfileFavoritesQuery{number} = query
  Show.display(context, fragment, username, number, True{})
