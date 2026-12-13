import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Contract.bend as Contract
import bend-web-framework@0.1.1.0/Controller.bend as Controller

def action(context: Controller.Context) -> IO(GenApi.LogoutResponse):
  do IO<GenApi.LogoutResponse>:
    return GenApi.Logout303{Contract.SignOut{context, GenApi.target_home(None{}, None{}, None{})}}
