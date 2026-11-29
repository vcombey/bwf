import Base
import ../../../../Application/Journal.openapi.yaml as Api
import ../../../../../../libs/sql/Sql.bend as Sql
import ../../../../../../src/Bwf/Controller.bend as Controller
import ../../../../Application/Journal.bend as Journal
import ../../../View/Account.bsx as AccountView

def page(account: Sql.Outcome(Maybe<&2, Journal.Settings>)) -> Api.MemberPageResponse:
  match account:
    case Done{Some{profile}}: Api.MemberPage200{"Settings", AccountView.settings(profile)}
    case _: Api.MemberPage500{"Request failed"}

def action(context: Controller.SignedIn) -> IO(Api.MemberPageResponse):
  Controller.SignedIn{database, user, _} = context
  do IO<Api.MemberPageResponse>:
    profile <- sql(database) as Journal.Settings """
      SELECT username, email, COALESCE(bio, '') AS bio, COALESCE(image, '') AS image
      FROM users WHERE id = ${user}
    """
    return page(profile)
