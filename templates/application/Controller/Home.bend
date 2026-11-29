import Base
import Bwf.Controller as Controller
import ../openapi.yaml as Api
import ../View/Home.bsx as View

def action(context: Controller.Config) -> IO(Api.HomeResponse):
  do IO<Api.HomeResponse>:
    return Api.Home200{View.page()}
