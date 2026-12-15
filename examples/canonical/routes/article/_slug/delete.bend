import Base
import ../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.2.0/Accept.bend as Accept
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def deleted(format: Accept.Representation) -> GenApi.ArticleWriteResponse:
  match format:
    case Accept.Html{}: GenApi.ArticleWrite303{GenApi.redirect_to(GenApi.target_home(None{}, None{}, None{}))}
    case Accept.Json{}: GenApi.ArticleWrite204{}

def action(context: Controller.SignedIn, format: Accept.Representation, slug: GenApi.ArticleSlug) -> Action.Task<GenApi.ArticleWriteResponse>:
  Controller.SignedIn{_, author, _} = context
  do Action.Task:
    _ <- sql """
      DELETE FROM articles
      WHERE slug = ${slug} AND author_id = ${author}
      RETURNING id
    """
    return deleted(format)
