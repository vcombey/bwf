import Base
import ./Gen/Db.bend as Tables

def title(article: Tables.Article) -> String:
  Tables.Article.title(article)
