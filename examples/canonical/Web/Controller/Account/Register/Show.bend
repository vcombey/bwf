import Base
import ../../../../Application/Journal.openapi.yaml as Api
import Bwf.Controller as Controller
import ../../../View/Account.bsx as AccountView

def action(context: Controller.Context) -> IO(Api.AccountPageResponse):
  IO.pure(Api.AccountPageResponse, Api.AccountPage200{"Create an account", AccountView.register()})
