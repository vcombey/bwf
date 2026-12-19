import Base
import ../../../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Controller.bend as Controller

import ../get.bend as Show

def respond(view: Show.View) -> Gen.ProfileFavoritesResponse:
  match view:
    case Show.Page{body}: Gen.ProfileFavorites200{body}
    case Show.Unchanged{}: Gen.ProfileFavoritesUnchanged{}
    case Show.Missing{}: Gen.ProfileFavorites404{}
    case Show.Failed{}: Gen.ProfileFavorites500{}

def action(context: Controller.Context, username: Gen.Username, query: Gen.ProfileFavoritesQuery) -> IO(Gen.ProfileFavoritesResponse):
  Gen.ProfileFavoritesQuery{number} = query
  do IO<Gen.ProfileFavoritesResponse>:
    view : Show.View <- Show.display(context, username, number, True{})
    return respond(view)
