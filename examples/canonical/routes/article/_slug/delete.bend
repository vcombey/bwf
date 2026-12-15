import Base
import ../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.1.0/Action.bend as Action
import bend-web-framework@0.1.1.0/Contract.bend as Contract
import bend-web-framework@0.1.1.0/Controller.bend as Controller
import bend-web-framework@0.1.1.0/Sql.bend as Sql

def by_address(context: Controller.SignedIn, id: String) -> IO(GenApi.ArticleWriteResponse):
  Controller.SignedIn{_, raw_user, _} = context
  author = {Sql.Id{raw_user} : Sql.Id<"users">}
  -R = GenApi.ArticleWriteResponse
  Action.run(R, do Action.Task<R, R>:
    _ : Sql.Id<"articles"> <- Action.require(R, Sql.Id<"articles">, sql """
      DELETE FROM articles
      WHERE
        slug = ${id}
        AND author_id = ${author}
      RETURNING
        id
    """, GenApi.ArticleWrite404{"Article not found or not owned by you"}, GenApi.ArticleWrite500{"Request failed"})
    return GenApi.ArticleWrite303{Contract.To{GenApi.target_home(None{}, None{}, None{})}})

def action(context: Controller.SignedIn, slug: GenApi.ArticleSlug) -> IO(GenApi.ArticleWriteResponse):
  by_address(context, GenApi.encode_ArticleSlug(slug))
