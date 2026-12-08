import Base
import ../../../openapi.yaml as Api
import Bwf.Controller as Controller
import ../../article/_slug/delete.bend as Delete

def action(context: Controller.SignedIn, address: Api.ArticleAddress) -> IO(Api.ArticleWriteResponse):
  Delete.by_address(context, Api.encode_ArticleAddress(address))
