import Base
import ../../../../Application/Journal.openapi.yaml as Api
import Bwf.Controller as Controller
import ../Show.bend as Show

def action(context: Controller.Context, address: Api.ArticleAddress) -> IO(Api.ArticlePageResponse):
  Show.by_address(context, Api.encode_ArticleAddress(address))
