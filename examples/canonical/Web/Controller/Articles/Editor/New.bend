import Base
import ../../../../Application/Journal.openapi.yaml as Api
import ../../../../../../src/Bwf/Controller.bend as Controller
import ./Show.bend as Show

def action(context: Controller.SignedIn) -> IO(Api.MemberPageResponse):
  Show.action(context)
