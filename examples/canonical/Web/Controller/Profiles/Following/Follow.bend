import Base
import ../../../../Application/Journal.openapi.yaml as Api
import ../../../../../../src/Bwf/Controller.bend as Controller
import ../../../Responses.bend as Responses

def action(context: Controller.SignedIn, live: Bool, username: Api.Username) -> IO(Api.SocialResponse):
  Controller.SignedIn{database, +user, _} = context
  +address = username
  target = Api.encode_Username(address)
  do IO<Api.SocialResponse>:
    result <- sql(database) """
      INSERT INTO follows (follower, followed) SELECT ${user}, id FROM users
      WHERE username = ${target} AND id <> ${user}
      ON CONFLICT DO NOTHING
    """
    return Responses.follow(result, live, address)
