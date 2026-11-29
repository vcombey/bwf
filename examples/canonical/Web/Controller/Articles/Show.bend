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
    article : Sql.Outcome(Maybe<&2, Journal.Entry>) <- Journal.article(database, viewer, address)
    shown(article, database, viewer)

def article(context: Controller.Context, slug: Api.ArticleSlug) -> IO(Api.ArticlePageResponse):
  action(context, Api.encode_ArticleSlug(slug))

def alias(context: Controller.Context, address: Api.ArticleAddress) -> IO(Api.ArticlePageResponse):
  action(context, Api.encode_ArticleAddress(address))
