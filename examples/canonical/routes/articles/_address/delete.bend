import Base
import ../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Controller.bend as Controller

import ../../article/_slug/delete.bend as Delete

def action(context: Controller.SignedIn, address: GenApi.ArticleAddress) -> IO(GenApi.ArticleWriteResponse):
  Delete.by_address(context, GenApi.encode_ArticleAddress(address))
