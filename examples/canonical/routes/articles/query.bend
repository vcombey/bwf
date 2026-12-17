import Base
import ../../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def filter_tags(values: List<&2, String>) -> List<&2, Gen.ArticleTags>:
  match values:
    case Nil{}: []
    case value <> rest: Gen.ArticleTags{value} <> filter_tags(rest)

def action(config: Controller.Config, filters: Gen.ArticleSearch) -> Action.Task<Gen.SearchArticlesResponse>:
  Gen.ArticleSearch{by_author, with_tags, from_unix, until_unix} = filters
  +authors : List<&2, Gen.Username> = Maybe.default(&2, List<&2, Gen.Username>, by_author, [])
  tags = filter_tags(Maybe.default(&2, List<&2, String>, with_tags, []))
  do Action.Task:
    rows <- sql as Gen.ArticleHit """
      SELECT a.slug, a.title, u.username AS author
      FROM articles a
      JOIN users u ON u.id = a.author_id
      WHERE
        (cardinality(${authors}::text[]) = 0 OR u.username = ANY (${authors}::text[]))
        AND a.tags @> ${tags}::text[]
        AND a.created_at >= COALESCE(to_timestamp(${from_unix}::bigint), '-infinity'::timestamptz)
        AND a.created_at < COALESCE(to_timestamp(${until_unix}::bigint), 'infinity'::timestamptz)
      ORDER BY a.created_at DESC, a.id DESC
      LIMIT 50
    """
    return Gen.SearchArticles200{Gen.SearchArticles200Payload{rows}}
