import Base
import ../../../../Application/Journal.openapi.yaml as Api
import Bwf.Controller as Controller
import ./Show.bend as Show

def action(context: Controller.SignedIn) -> IO(Api.MemberPageResponse):
  Show.action(context)
