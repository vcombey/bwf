import Base
import ../Application/Journal.openapi.yaml as Api
import ../../../src/Bwf/Contract.bend as Contract
import ../../../libs/sql/Sql.bend as Sql
import ../../../libs/json/Json.bend as Json

def article_rows(rows: Sql.Outcome(List<&2, Json.Json>)) -> Sql.Outcome(List<&2, Api.ArticleView>):
  do Result<&2, &2, String, List<&2, Api.ArticleView>>:
    payloads : List<&2, Json.Json> <- rows
    Contract.read_items(~Api.ArticleView, ~Api.read_json_ArticleView, payloads)

def redirect_article(result: Sql.Outcome(Api.ArticleSlug)) -> Api.ArticleWriteResponse:
  match result:
    case Done{slug}: Api.ArticleWrite303{Contract.To{Api.target_article(slug)}}
    case Fail{_}: Api.ArticleWrite500{"Request failed"}

def article_saved(result: Sql.Outcome(Maybe<&2, String>)) -> Api.ArticleWriteResponse:
  match result:
    case Done{Some{slug}}: redirect_article(Api.make_ArticleSlug(slug))
    case Done{None{}}: Api.ArticleWrite404{"Article not found or not owned by you"}
    case Fail{_}: Api.ArticleWrite500{"Request failed"}

def invalid_article() -> IO(Api.ArticleWriteResponse):
  IO.pure(Api.ArticleWriteResponse, Api.ArticleWrite422{"Title, description and body are required and must fit their length limits"})

def comment(result: Sql.Outcome(Sql.Integer), live: Bool, slug: Api.ArticleSlug) -> Api.CommentResponse:
  match result live:
    case Fail{_} _: Api.Comment500{"Request failed"}
    case Done{Sql.Integer{"0"}} _: Api.Comment404{"Article or comment not found"}
    case Done{_} True{}: Api.Comment204{}
    case Done{_} False{}: Api.Comment303{Contract.To{Api.target_article(slug)}}

def favorite(result: Sql.Outcome(Bool), live: Bool, slug: Api.ArticleSlug) -> Api.FavoriteResponse:
  match result live:
    case Fail{_} _: Api.Favorite500{"Request failed"}
    case Done{False{}} _: Api.Favorite404{"Article not found"}
    case Done{True{}} True{}: Api.Favorite204{}
    case Done{True{}} False{}: Api.Favorite303{Contract.To{Api.target_article(slug)}}

def follow(result: Sql.Outcome(Sql.Integer), live: Bool, username: Api.Username) -> Api.SocialResponse:
  match result live:
    case Fail{_} _: Api.Social500{"Request failed"}
    case Done{_} True{}: Api.Social204{}
    case Done{_} False{}: Api.Social303{Contract.To{Api.target_profile(username, None{})}}
