import Base
import ../../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Contract.bend as Contract
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Sql.bend as Sql

def follow_response(result: Sql.Outcome(Sql.Integer), live: Bool, username: GenApi.Username) -> GenApi.SocialResponse:
  match result live:
    case Fail{_} _: GenApi.Social500{"Request failed"}
    case Done{_} True{}: GenApi.Social204{}
    case Done{_} False{}: GenApi.Social303{Contract.To{GenApi.target_profile(username, None{})}}

def action(context: Controller.SignedIn, live: Bool, username: GenApi.Username) -> IO(GenApi.SocialResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  +address = username
  target = GenApi.encode_Username(address)
  do IO<GenApi.SocialResponse>:
    result <- sql """
      INSERT INTO follows (follower, followed) SELECT ${user}, id FROM users
      WHERE username = ${target} AND id <> ${user}
      ON CONFLICT DO NOTHING
    """
    return follow_response(result, live, address)
