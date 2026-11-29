import Base
import ../../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Controller as Controller
import Bwf.Sql as Sql

def follow_response(result: Sql.Outcome(Sql.Integer), live: Bool, username: Api.Username) -> Api.SocialResponse:
  match result live:
    case Fail{_} _: Api.Social500{"Request failed"}
    case Done{_} True{}: Api.Social204{}
    case Done{_} False{}: Api.Social303{Contract.To{Api.target_profile(username, None{})}}

def action(context: Controller.SignedIn, live: Bool, username: Api.Username) -> IO(Api.SocialResponse):
  Controller.SignedIn{database, raw_user, _} = context
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +address = username
  target = Api.encode_Username(address)
  do IO<Api.SocialResponse>:
    result <- sql(database) """
      INSERT INTO follows (follower, followed) SELECT ${user}, id FROM users
      WHERE username = ${target} AND id <> ${user}
      ON CONFLICT DO NOTHING
    """
    return follow_response(result, live, address)
