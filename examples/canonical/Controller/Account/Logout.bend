import Base
import ../../openapi.yaml as Api
import Bwf.Contract as Contract
import Bwf.Controller as Controller

def action(context: Controller.Context) -> IO(Api.LogoutResponse):
  do IO<Api.LogoutResponse>:
    return Api.Logout303{Contract.SignOut{context, Api.target_home(None{}, None{}, None{})}}
