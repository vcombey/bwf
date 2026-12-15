import Base
import ../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

import ./post.bend as Follow

def action(context: Controller.SignedIn, live: Bool, name: GenApi.Username) -> Action.Task<GenApi.SocialResponse>:
  Controller.SignedIn{_, user, _} = context
  +username = name
  do Action.Task:
    _ <- sql """
      DELETE FROM follows
      WHERE
        follower = ${user}
        AND followed = (SELECT id FROM users WHERE username = ${username})
    """
    return Follow.response(live, username)
