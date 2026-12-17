import Base
import ../../Gen.bend as Gen

import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def action(context: Controller.Context) -> IO(Gen.LogoutResponse):
  do IO<Gen.LogoutResponse>:
    return Gen.Logout303{Contract.SignOut{context, Gen.target_home(None{}, None{}, None{})}}
