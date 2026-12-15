import Base
import ../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Controller.bend as Controller

import ../../../Model/Account/Identity.bend as Identity

def by_address(context: Controller.SignedIn, slug: String) -> Action.Task<GenApi.ArticleWriteResponse>:
  do Action.Task:
    _ <- sql """
      DELETE FROM articles
      WHERE slug = ${slug} AND author_id = ${Identity.user_id(context)}
      RETURNING id
    """
    return redirect(url("/"))

def action(context: Controller.SignedIn, slug: GenApi.ArticleSlug) -> IO(GenApi.ArticleWriteResponse):
  by_address(context, GenApi.encode_ArticleSlug(slug))
