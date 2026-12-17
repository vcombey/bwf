import Base
import ../../../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def action(context: Controller.SignedIn, username: Gen.Username) -> Action.Task<Gen.SocialResponse>:
  Controller.SignedIn{_, +user, _} = context
  do Action.Task:
    _ <- sql """
      INSERT INTO follows (follower, followed)
      SELECT ${user}, id FROM users WHERE username = ${username} AND id <> ${user}
      ON CONFLICT DO NOTHING
    """
    return Gen.Social204{}
