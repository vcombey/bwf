import Base
import ../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def response(live: Bool, username: GenApi.Username) -> GenApi.SocialResponse:
  match live:
    case True{}: GenApi.Social204{}
    case False{}: GenApi.Social303{Contract.To{GenApi.target_profile(username, None{})}}

def action(context: Controller.SignedIn, live: Bool, name: GenApi.Username) -> Action.Task<GenApi.SocialResponse>:
  Controller.SignedIn{_, +user, _} = context
  +username = name
  do Action.Task:
    _ <- sql """
      INSERT INTO follows (follower, followed)
      SELECT ${user}, id FROM users WHERE username = ${username} AND id <> ${user}
      ON CONFLICT DO NOTHING
    """
    return response(live, username)
