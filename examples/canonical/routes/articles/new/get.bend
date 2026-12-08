import Base
import ../../../openapi.yaml as Api
import Bwf.Controller as Controller
import ../../editor/get.bend as Show

def action(context: Controller.SignedIn) -> IO(Api.MemberPageResponse):
  Show.action(context)
