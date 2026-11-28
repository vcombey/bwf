import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/Session.bend as Session
import ../../../Application/Journal.bend as Journal
import ../../View/Article.bsx as Article

def rendered(slug: Sql.Outcome(Api.ArticleSlug), comments: Sql.Outcome(List<&2, Journal.Comment>), +entry: Journal.Entry, signed: Bool) -> Api.ArticlePageResponse:
  match slug comments:
    case _ Fail{_}: Api.ArticlePage500{"Request failed"}
    case Fail{_} _: Api.ArticlePage500{"Invalid stored article slug"}
    case Done{address} Done{rows}:
      Journal.Entry{_, title, _, _, _, _, _, _, _, _, _} = entry
      Api.ArticlePage200{title, Article.content(address, entry, rows, signed)}

def shown(found: Sql.Outcome(Maybe<&2, Journal.Entry>), database: String, +viewer: String) -> IO(Api.ArticlePageResponse):
  match found:
    case Fail{_}: IO.pure(Api.ArticlePageResponse, Api.ArticlePage500{"Request failed"})
    case Done{None{}}: IO.pure(Api.ArticlePageResponse, Api.ArticlePage404{"Article not found"})
    case Done{Some{+entry}}:
      Journal.Entry{+slug, _, _, _, _, _, _, _, _, _, _} = entry
      do IO<Api.ArticlePageResponse>:
        comments <- sql(database) as Journal.Comment """
          SELECT c.id, u.username, c.body, COALESCE(to_char(c.created_at, 'Mon DD, YYYY'), '') AS published,
            COALESCE(c.author_id = ${viewer}, false) AS owner
          FROM article_comments c JOIN users u ON u.id = c.author_id JOIN articles a ON a.id = c.article_id
          WHERE a.slug = ${slug} ORDER BY c.id DESC
        """
        return rendered(Api.make_ArticleSlug(slug), comments, entry, Bool.not(String.is_empty(viewer)))

def action(context: Controller.Context, +address: String) -> IO(Api.ArticlePageResponse):
  Controller.Context{config, session} = context
  +database = Controller.database(config)
  +viewer = Text.value_or(Session.user_id(session), "")
  do IO<Api.ArticlePageResponse>:
    article <- sql(database) as Journal.Entry """
      SELECT a.slug, a.title, a.description, a.body, u.username,
        COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published,
        COALESCE(array_to_string(a.tags, ','), '') AS tags,
        COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS likes,
        EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}) AS favorited,
        COALESCE(a.author_id = ${viewer}, false) AS owner,
        EXISTS (SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}) AS following
      FROM articles a JOIN users u ON u.id = a.author_id
      WHERE a.slug = ${address} OR a.id = ${address}
      ORDER BY (a.slug = ${address}) DESC LIMIT 1
    """
    shown(article, database, viewer)

def article(context: Controller.Context, slug: Api.ArticleSlug) -> IO(Api.ArticlePageResponse):
  action(context, Api.encode_ArticleSlug(slug))

def alias(context: Controller.Context, address: Api.ArticleAddress) -> IO(Api.ArticlePageResponse):
  action(context, Api.encode_ArticleAddress(address))
