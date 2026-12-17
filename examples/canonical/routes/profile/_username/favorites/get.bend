import Base
import ../../../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Controller.bend as Controller

import ../get.bend as Show

def action(context: Controller.Context, fragment: Bool, username: Gen.Username, query: Gen.ProfileFavoritesQuery) -> IO(Gen.ProfilePageResponse):
  Gen.ProfileFavoritesQuery{number} = query
  Show.display(context, fragment, username, number, True{})
