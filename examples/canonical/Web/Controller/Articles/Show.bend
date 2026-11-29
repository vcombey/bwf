import Base
import ../../../Application/Journal.openapi.yaml as Api
import Bwf.Accept as Accept
import Bwf.Text as Text
import Bwf.Sql as Sql
import Bwf.Controller as Controller
import Bwf.Session as Session
import Bwf.Json as Json
import ../../View/Article.bsx as Article

def rendered(address: Api.ArticleSlug, comments: Sql.Outcome(List<&2, Api.Comment>), view: Api.ArticleView, signed: Bool) -> Api.ArticlePageResponse<Accept.Html{}>:
  match comments:
    case Fail{_}: Api.ArticlePage500{"Request failed"}
    case Done{rows}: Api.ArticlePage200{Article.content(address, view, rows, signed)}

def present(format: Accept.Representation, address: Sql.Outcome(Api.ArticleSlug), view: Api.ArticleView, database: String, +viewer: String) -> IO(Api.ArticlePageResponse<format>):
  match format address:
    case selected Fail{_}:
      do IO<Api.ArticlePageResponse<selected>>:
        return Api.ArticlePage500{"Invalid stored article slug"}
    case Accept.Html{} Done{+slug}:
      key = Api.encode_ArticleSlug(slug)
      do IO<Api.ArticlePageResponse<Accept.Html{}>>:
        comments <- sql(database) as Api.Comment """
          SELECT COALESCE(c.id::text, '') AS id, u.username, c.body, COALESCE(to_char(c.created_at, 'Mon DD, YYYY'), '') AS published,
            COALESCE(c.author_id = ${viewer}, false) AS owner
          FROM article_comments c JOIN users u ON u.id = c.author_id JOIN articles a ON a.id = c.article_id
          WHERE a.slug = ${key} ORDER BY c.id DESC
        """
        return rendered(slug, comments, view, Bool.not(String.is_empty(viewer)))
    case Accept.Json{} Done{_}:
      Api.ArticleView{article, _, _} = view
      do IO<Api.ArticlePageResponse<Accept.Json{}>>:
        return Api.ArticlePage200{article}

def decoded(format: Accept.Representation, result: Sql.Outcome(Api.ArticleView), database: String, viewer: String) -> IO(Api.ArticlePageResponse<format>):
  match result:
    case Fail{_}:
      do IO<Api.ArticlePageResponse<format>>:
        return Api.ArticlePage500{"Request failed"}
    case Done{+view}:
      Api.ArticleView{Api.Article{slug, _, _, _, _, _, _, _}, _, _} = view
      present(format, Api.make_ArticleSlug(slug), view, database, viewer)

def shown(format: Accept.Representation, found: Sql.Outcome(Maybe<&2, Json.Json>), database: String, viewer: String) -> IO(Api.ArticlePageResponse<format>):
  match found:
    case Fail{_}:
      do IO<Api.ArticlePageResponse<format>>:
        return Api.ArticlePage500{"Request failed"}
    case Done{None{}}:
      do IO<Api.ArticlePageResponse<format>>:
        return Api.ArticlePage404{"Article not found"}
    case Done{Some{payload}}: decoded(format, Api.read_json_ArticleView(payload), database, viewer)

def by_address(context: Controller.Context, format: Accept.Representation, +address: String) -> IO(Api.ArticlePageResponse<format>):
  Controller.Context{config, session} = context
  +database = Controller.database(config)
  +viewer = Text.value_or(Session.user_id(session), "")
  do IO<Api.ArticlePageResponse<format>>:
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
    shown(format, article, database, viewer)

def action(context: Controller.Context, format: Accept.Representation, slug: Api.ArticleSlug) -> IO(Api.ArticlePageResponse<format>):
  by_address(context, format, Api.encode_ArticleSlug(slug))
