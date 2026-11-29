import Base
import ../../../../Application/Journal.openapi.yaml as Api
import ../../../../../../src/Bwf/Controller.bend as Controller
import ../../../View/Editor.bsx as Editor

def action(context: Controller.SignedIn) -> IO(Api.MemberPageResponse):
  IO.pure(Api.MemberPageResponse, Api.MemberPage200{"Write an article", Editor.page("Write an article", None{}, "", "", "", "")})
