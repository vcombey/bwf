import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../View/Account.bsx as AccountView

def action(context: Controller.Context) -> IO(Api.AccountPageResponse):
  IO.pure(Api.AccountPageResponse, Api.AccountPage200{"Sign in", AccountView.login()})

def register(context: Controller.Context) -> IO(Api.AccountPageResponse):
  IO.pure(Api.AccountPageResponse, Api.AccountPage200{"Create an account", AccountView.register()})
