import Base
import ../../../../Application/Journal.openapi.yaml as Api
import Bwf.Controller as Controller
import ../../../View/Account.bsx as AccountView

def action(context: Controller.Context) -> IO(Api.AccountPageResponse):
  do IO<Api.AccountPageResponse>:
    return Api.AccountPage200{AccountView.register()}
