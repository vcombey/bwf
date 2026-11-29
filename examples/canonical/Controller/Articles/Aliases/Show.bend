import Base
import ../../../openapi.yaml as Api
import Bwf.Accept as Accept
import Bwf.Controller as Controller
import Bwf.RefreshPolicy as Refresh
import ../Show.bend as Show

def watch(context: Controller.Context, format: Accept.Representation, address: Api.ArticleAddress) -> Refresh.Policy:
  Show.refresh_policy(format, Api.encode_ArticleAddress(address))

def action(context: Controller.Context, format: Accept.Representation, address: Api.ArticleAddress) -> IO(Api.ArticlePageResponse<format>):
  Show.by_address(context, format, Api.encode_ArticleAddress(address))
