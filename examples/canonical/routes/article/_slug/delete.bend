import Base
import ../../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.0.0/Contract.bend as Contract
import bend-web-framework@0.1.0.0/Controller.bend as Controller
import bend-web-framework@0.1.0.0/Sql.bend as Sql

def deleted(result: Result<&2, &2, String, Maybe<&2, Sql.Id<"articles">>>) -> GenApi.ArticleWriteResponse:
  match result:
    case Fail{_}: GenApi.ArticleWrite500{"Request failed"}
    case Done{Some{_}}: GenApi.ArticleWrite303{Contract.To{GenApi.target_home(None{}, None{}, None{})}}
    case Done{None{}}: GenApi.ArticleWrite404{"Article not found or not owned by you"}

def by_address(context: Controller.SignedIn, id: String) -> IO(GenApi.ArticleWriteResponse):
  Controller.SignedIn{_, raw_user, _} = context
  +author = {Sql.Id{raw_user} : Sql.Id<"users">}
  do IO<GenApi.ArticleWriteResponse>:
    result <- sql """
      DELETE FROM articles
      WHERE slug = ${id} AND author_id = ${author}
      RETURNING id
    """
    return deleted(result)

def action(context: Controller.SignedIn, slug: GenApi.ArticleSlug) -> IO(GenApi.ArticleWriteResponse):
  by_address(context, GenApi.encode_ArticleSlug(slug))
