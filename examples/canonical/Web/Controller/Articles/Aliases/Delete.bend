import Base
import ../../../../Application/Journal.openapi.yaml as Api
import ../../../../../../src/Bwf/Controller.bend as Controller
import ../Delete.bend as Delete

def action(context: Controller.SignedIn, slug: Api.ArticleSlug) -> IO(Api.ArticleWriteResponse):
  Delete.action(context, slug)
