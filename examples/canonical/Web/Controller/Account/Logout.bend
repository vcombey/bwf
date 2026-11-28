import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../src/Bwf/Contract.bend as Contract
import ../../../../../src/Bwf/Controller.bend as Controller

def action(context: Controller.Context) -> IO(Api.LogoutResponse):
  IO.pure(Api.LogoutResponse, Api.Logout303{Contract.SignOut{context, Api.target_home(None{}, None{}, None{})}})
