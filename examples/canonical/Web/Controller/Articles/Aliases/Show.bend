import Base
import ../../../../Application/Journal.openapi.yaml as Api
import Bwf.Accept as Accept
import Bwf.Controller as Controller
import ../Show.bend as Show

def action(context: Controller.Context, format: Accept.Representation, address: Api.ArticleAddress) -> IO(Api.ArticlePageResponse<format>):
  Show.by_address(context, format, Api.encode_ArticleAddress(address))
