import Base
import ./Journal.openapi.yaml as Api
import ../../../libs/sql/Sql.bend as Sql

def list_articles(database: String) -> IO(Sql.Outcome(List<&2, Api.ArticleSummary>)):
  do IO<Sql.Outcome(List<&2, Api.ArticleSummary>)>:
    articles <- sql(database) as Api.ArticleSummary """
      SELECT id, title, body, author_id
      FROM articles
      ORDER BY created_at DESC
      LIMIT 100
    """
    return articles
