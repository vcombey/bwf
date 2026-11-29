import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/Session.bend as Session
import ../../../Application/Journal.bend as Journal
import ../../View/Article.bsx as Article

def rendered(slug: Sql.Outcome(Api.ArticleSlug), comments: Sql.Outcome(List<&2, Journal.Comment>), +article: Journal.Article, signed: Bool) -> Api.ArticlePageResponse:
  match slug comments:
    case _ Fail{_}: Api.ArticlePage500{"Request failed"}
    case Fail{_} _: Api.ArticlePage500{"Invalid stored article slug"}
    case Done{address} Done{rows}:
      Journal.Article{_, title, _, _, _, _, _, _, _, _, _} = article
      Api.ArticlePage200{title, Article.content(address, article, rows, signed)}

def shown(found: Sql.Outcome(Maybe<&2, Journal.Article>), database: String, +viewer: String) -> IO(Api.ArticlePageResponse):
  match found:
    case Fail{_}: IO.pure(Api.ArticlePageResponse, Api.ArticlePage500{"Request failed"})
    case Done{None{}}: IO.pure(Api.ArticlePageResponse, Api.ArticlePage404{"Article not found"})
    case Done{Some{+article}}:
      Journal.Article{+slug, _, _, _, _, _, _, _, _, _, _} = article
      do IO<Api.ArticlePageResponse>:
        comments <- sql(database) as Journal.Comment """
          SELECT c.id, u.username, c.body, COALESCE(to_char(c.created_at, 'Mon DD, YYYY'), '') AS published,
            COALESCE(c.author_id = ${viewer}, false) AS owner
          FROM article_comments c JOIN users u ON u.id = c.author_id JOIN articles a ON a.id = c.article_id
          WHERE a.slug = ${slug} ORDER BY c.id DESC
        """
        return rendered(Api.make_ArticleSlug(slug), comments, article, Bool.not(String.is_empty(viewer)))

def by_address(context: Controller.Context, +address: String) -> IO(Api.ArticlePageResponse):
  Controller.Context{config, session} = context
  +database = Controller.database(config)
  +viewer = Text.value_or(Session.user_id(session), "")
  do IO<Api.ArticlePageResponse>:
    article : Sql.Outcome(Maybe<&2, Journal.Article>) <- Journal.article(database, viewer, address)
    shown(article, database, viewer)

def action(context: Controller.Context, slug: Api.ArticleSlug) -> IO(Api.ArticlePageResponse):
  by_address(context, Api.encode_ArticleSlug(slug))
