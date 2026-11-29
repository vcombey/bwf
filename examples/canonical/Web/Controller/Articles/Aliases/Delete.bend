import Base
import ../../../../Application/Journal.openapi.yaml as Api
import Bwf.Controller as Controller
import ../Delete.bend as Delete

def action(context: Controller.SignedIn, slug: Api.ArticleSlug) -> IO(Api.ArticleWriteResponse):
  Delete.action(context, slug)
