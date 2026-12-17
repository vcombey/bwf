import Base
import ../../Gen/Api.bend as GenApi

import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/Controller.bend as Controller

def action(config: Controller.Config, filters: GenApi.ArticleSearch) -> Action.Task<GenApi.SearchArticlesResponse>:
  GenApi.ArticleSearch{by_author, with_tags, from_unix, until_unix} = filters
  +authors : List<&2, String> = Maybe.default(&2, List<&2, String>, by_author, [])
  tags : List<&2, String> = Maybe.default(&2, List<&2, String>, with_tags, [])
  do Action.Task:
    rows <- sql as GenApi.ArticleHit """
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
    return GenApi.SearchArticles200{GenApi.SearchArticles200Payload{rows}}
