import Base
import ../../../Application/Journal.openapi.yaml as Api
import ../../../../../libs/http/Text.bend as Text
import ../../../../../libs/sql/Sql.bend as Sql
import ../../../../../src/Bwf/Controller.bend as Controller
import ../../../../../src/Bwf/Session.bend as Session
import ../../../../../libs/json/Json.bend as Json
import ../../View/Article.bsx as Article

def rendered(slug: Sql.Outcome(Api.ArticleSlug), comments: Sql.Outcome(List<&2, Api.Comment>), +view: Api.ArticleView, signed: Bool) -> Api.ArticlePageResponse:
  match slug comments:
    case _ Fail{_}: Api.ArticlePage500{"Request failed"}
    case Fail{_} _: Api.ArticlePage500{"Invalid stored article slug"}
    case Done{address} Done{rows}:
      Api.ArticleView{+article, _, _} = view
      Api.Article{_, title, _, _, _, _, _, _} = article
      Api.ArticlePage200{_ => (title, Article.content(address, view, rows, signed)), _ => article}

def read_comments(result: Sql.Outcome(Api.ArticleView), database: String, +viewer: String) -> IO(Api.ArticlePageResponse):
  match result:
    case Fail{_}: IO.pure(Api.ArticlePageResponse, Api.ArticlePage500{"Request failed"})
    case Done{+view}:
      Api.ArticleView{Api.Article{+slug, _, _, _, _, _, _, _}, _, _} = view
      do IO<Api.ArticlePageResponse>:
        comments <- sql(database) as Api.Comment """
          SELECT COALESCE(c.id::text, '') AS id, u.username, c.body, COALESCE(to_char(c.created_at, 'Mon DD, YYYY'), '') AS published,
            COALESCE(c.author_id = ${viewer}, false) AS owner
          FROM article_comments c JOIN users u ON u.id = c.author_id JOIN articles a ON a.id = c.article_id
          WHERE a.slug = ${slug} ORDER BY c.id DESC
        """
        return rendered(Api.make_ArticleSlug(slug), comments, view, Bool.not(String.is_empty(viewer)))

def shown(found: Sql.Outcome(Maybe<&2, Json.Json>), database: String, viewer: String) -> IO(Api.ArticlePageResponse):
  match found:
    case Fail{_}: IO.pure(Api.ArticlePageResponse, Api.ArticlePage500{"Request failed"})
    case Done{None{}}: IO.pure(Api.ArticlePageResponse, Api.ArticlePage404{"Article not found"})
    case Done{Some{payload}}: read_comments(Api.read_json_ArticleView(payload), database, viewer)

def by_address(context: Controller.Context, +address: String) -> IO(Api.ArticlePageResponse):
  Controller.Context{config, session} = context
  +database = Controller.database(config)
  +viewer = Text.value_or(Session.user_id(session), "")
  do IO<Api.ArticlePageResponse>:
    article <- sql(database) """
      SELECT COALESCE(jsonb_build_object(
        'article', jsonb_build_object(
          'slug', a.slug, 'title', a.title, 'description', a.description,
          'body', a.body,
          'author', jsonb_build_object('username', u.username, 'following',
            EXISTS (SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer})),
          'tagList', COALESCE(to_jsonb(array_remove(a.tags, NULL::text)), '[]'::jsonb),
          'favoritesCount', (SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id),
          'favorited', EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer})
        ),
        'published', COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), ''),
        'owner', COALESCE(a.author_id = ${viewer}, false)
      ), '{}'::jsonb)
      FROM articles a JOIN users u ON u.id = a.author_id
      WHERE a.slug = ${address} OR a.id = ${address}
      ORDER BY (a.slug = ${address}) DESC LIMIT 1
    """
    shown(article, database, viewer)

def action(context: Controller.Context, slug: Api.ArticleSlug) -> IO(Api.ArticlePageResponse):
  by_address(context, Api.encode_ArticleSlug(slug))
