import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller

def completed(result: Sql.Outcome(Sql.Integer), username: Api.Username) -> Api.SocialResponse:
  match result:
    case Fail{_}: Api.Social500{"Request failed"}
    case Done{_}: Api.Social303{Contract.To{Api.target_profile(username, None{})}}

def add(context: Controller.SignedIn, username: Api.Username) -> IO(Api.SocialResponse):
  Controller.SignedIn{database, +user, _} = context
  +address = username
  target = Api.encode_Username(address)
  do IO<Api.SocialResponse>:
    result <- sql(database) """
      INSERT INTO follows (follower, followed) SELECT ${user}, id FROM users
      WHERE username = ${target} AND id <> ${user}
      ON CONFLICT DO NOTHING
    """
    return completed(result, address)

def remove(context: Controller.SignedIn, username: Api.Username) -> IO(Api.SocialResponse):
  Controller.SignedIn{database, user, _} = context
  +address = username
  target = Api.encode_Username(address)
  do IO<Api.SocialResponse>:
    result <- sql(database) """
      DELETE FROM follows WHERE follower = ${user} AND followed = (SELECT id FROM users WHERE username = ${target})
    """
    return completed(result, address)
