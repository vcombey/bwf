import Base
import ../../../../Application/Journal.openapi.yaml as Api
import ../../../../../../src/Bwf/Controller.bend as Controller
import ../Show.bend as Show

def action(context: Controller.Context, address: Api.ArticleAddress) -> IO(Api.ArticlePageResponse):
  Show.by_address(context, Api.encode_ArticleAddress(address))
