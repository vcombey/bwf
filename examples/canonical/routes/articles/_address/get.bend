import Base
import ../../../openapi.yaml as Api
import Bwf.Accept as Accept
import Bwf.Controller as Controller
import ../../article/_slug/get.bend as Show

def action(context: Controller.Context, format: Accept.Representation, address: Api.ArticleAddress) -> IO(Api.ArticlePageResponse<format>):
  Show.by_address(context, format, Api.encode_ArticleAddress(address))
