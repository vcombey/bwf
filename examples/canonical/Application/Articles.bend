import Base
import ../../../libs/sql/Sql.bend as Sql

type ArticleSummary is Data:
  ArticleSummary{id: String, title: String, body: String, author_id: String}

def list_articles(database: String) -> IO(Sql.Outcome(List<&2, ArticleSummary>)):
  do IO<Sql.Outcome(List<&2, ArticleSummary>)>:
    articles <- sql(database) as ArticleSummary """
      SELECT id, title, body, author_id
      FROM articles
      ORDER BY created_at DESC
      LIMIT 100
    """
    return articles
