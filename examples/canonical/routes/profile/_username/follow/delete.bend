import Base
import ../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Sql.bend as Sql

import ./post.bend as Follow

def action(context: Controller.SignedIn, live: Bool, username: GenApi.Username) -> IO(GenApi.SocialResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +address = username
  target = GenApi.encode_Username(address)
  -R = GenApi.SocialResponse
  Action.run(R, do Action.Task<R, R>:
    _ <- sql """
      DELETE FROM follows
      WHERE
        follower = ${user}
        AND followed = (
          SELECT
            id
          FROM
            users
          WHERE
            username = ${target}
        )
    """
    return Follow.response(live, address))
