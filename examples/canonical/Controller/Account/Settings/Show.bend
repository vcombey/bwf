import Base
import ../../../openapi.yaml as Api
import Bwf.Sql as Sql
import Bwf.Controller as Controller
import ../../../View/Account.bsx as AccountView

def page(account: Sql.Outcome(Maybe<&2, Api.AccountSettings>)) -> Api.MemberPageResponse:
  match account:
    case Done{Some{profile}}: Api.MemberPage200{AccountView.settings(profile)}
    case _: Api.MemberPage500{"Request failed"}

def action(context: Controller.SignedIn) -> IO(Api.MemberPageResponse):
  Controller.SignedIn{database, raw_user, _} = context
  +user = {Sql.Id{raw_user} : Sql.Id<"users">}
  do IO<Api.MemberPageResponse>:
    profile <- sql(database) as Api.AccountSettings """
      SELECT username, email, COALESCE(bio, '') AS bio, COALESCE(image, '') AS image
      FROM users WHERE id = ${user}
    """
    return page(profile)
