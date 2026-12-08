import Base
import ../../openapi.yaml as Api
import Bwf.Controller as Controller
import Bwf.Sql as Sql

def results(rows: Sql.Outcome(List<&2, Api.ArticleHit>)) -> Api.SearchArticlesResponse:
  match rows:
    case Done{items}: Api.SearchArticles200{Api.SearchArticles200Payload{items}}
    case Fail{_}: Api.SearchArticles500{"Request failed"}

def action(config: Controller.Config, filters: Api.ArticleSearch) -> IO(Api.SearchArticlesResponse):
  Api.ArticleSearch{by_author, with_tags, from_unix, until_unix} = filters
  +authors : List<&2, String> = Maybe.default(&2, List<&2, String>, by_author, [])
  tags : List<&2, String> = Maybe.default(&2, List<&2, String>, with_tags, [])
  since : Maybe<&2, Sql.Integer> = Maybe.map(&2, U32, Sql.Integer, n => Sql.Integer{U32.show(n)}, from_unix)
  until : Maybe<&2, Sql.Integer> = Maybe.map(&2, U32, Sql.Integer, n => Sql.Integer{U32.show(n)}, until_unix)
  do IO<Api.SearchArticlesResponse>:
    rows <- sql as Api.ArticleHit """
      SELECT a.slug, a.title, u.username AS author
      FROM articles a JOIN users u ON u.id = a.author_id
      WHERE (cardinality(${authors}::text[]) = 0 OR u.username = ANY(${authors}::text[]))
        AND a.tags @> ${tags}::text[]
        AND a.created_at >= COALESCE(to_timestamp(${since}::bigint), '-infinity'::timestamptz)
        AND a.created_at < COALESCE(to_timestamp(${until}::bigint), 'infinity'::timestamptz)
      ORDER BY a.created_at DESC, a.id DESC LIMIT 50
    """
    return results(rows)
