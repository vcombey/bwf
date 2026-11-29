import Base
import ../../../../Application/Journal.openapi.yaml as Api
import Bwf.Controller as Controller
import ../../../View/Editor.bsx as Editor

def action(context: Controller.SignedIn) -> IO(Api.MemberPageResponse):
  do IO<Api.MemberPageResponse>:
    return Api.MemberPage200{Editor.page("Write an article", None{}, "", "", "", "")}
