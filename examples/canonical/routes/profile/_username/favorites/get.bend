import Base
import ../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Controller.bend as Controller

import ../get.bend as Show

def action(context: Controller.Context, fragment: Bool, username: GenApi.Username, query: GenApi.ProfileFavoritesQuery) -> IO(GenApi.ProfilePageResponse):
  GenApi.ProfileFavoritesQuery{number} = query
  Show.display(context, fragment, username, number, True{})
