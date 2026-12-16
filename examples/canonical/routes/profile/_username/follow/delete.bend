import Base
import ../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def action(context: Controller.SignedIn, username: GenApi.Username) -> Action.Task<GenApi.SocialResponse>:
  Controller.SignedIn{_, user, _} = context
  do Action.Task:
    _ <- sql """
      DELETE FROM follows
      WHERE
        follower = ${user}
        AND followed = (SELECT id FROM users WHERE username = ${username})
    """
    return GenApi.Social204{}
