import Base
import ../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.2.0/Accept.bend as Accept
import bend-web-framework@0.1.2.0/Controller.bend as Controller

import ../../article/_slug/get.bend as Show

def action(context: Controller.Context, format: Accept.Representation, address: GenApi.ArticleAddress) -> IO(GenApi.ArticlePageResponse<format>):
  Show.by_address(context, format, GenApi.encode_ArticleAddress(address))
