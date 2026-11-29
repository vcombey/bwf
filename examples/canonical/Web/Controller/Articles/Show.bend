import Base
import ../../../Application/Journal.openapi.yaml as Api
import Bwf.Accept as Accept
import Bwf.Action as Action
import Bwf.Text as Text
import Bwf.Sql as Sql
import Bwf.Controller as Controller
import Bwf.Session as Session
import Bwf.Json as Json
import ../../View/Article.bsx as Article

def decode_article(found: Sql.Outcome(Maybe<&2, Json.Json>)) -> Sql.Outcome(Maybe<&2, Api.ArticleView>):
  match found:
    case Fail{problem}: Fail{problem}
    case Done{None{}}: Done{None{}}
    case Done{Some{payload}}:
      do Result<&2, &2, String, Maybe<&2, Api.ArticleView>>:
        decoded : Api.ArticleView <- Api.read_json_ArticleView(payload)
        return Some{decoded}

def load_comments(database: String, key: String, viewer: String) -> IO(Sql.Outcome(List<&2, Api.Comment>)):
  do IO<Sql.Outcome(List<&2, Api.Comment>)>:
    comments <- sql(database) as Api.Comment """
      SELECT COALESCE(c.id::text, '') AS id, u.username, c.body, COALESCE(to_char(c.created_at, 'Mon DD, YYYY'), '') AS published,
        COALESCE(c.author_id = ${viewer}, false) AS owner
      FROM article_comments c JOIN users u ON u.id = c.author_id JOIN articles a ON a.id = c.article_id
      WHERE a.slug = ${key} ORDER BY c.id DESC
    """
    return comments

def present(format: Accept.Representation, address: Sql.Outcome(Api.ArticleSlug), view: Api.ArticleView, database: String, +viewer: String) -> Action.Task<Api.ArticlePageResponse<format>, Api.ArticlePageResponse<format>>:
  match format address:
    case selected Fail{_}:
      do Action.Task<Api.ArticlePageResponse<selected>, Api.ArticlePageResponse<selected>>:
        return Api.ArticlePage500{"Invalid stored article slug"}
    case Accept.Html{} Done{+slug}:
      do Action.Task<Api.ArticlePageResponse<Accept.Html{}>, Api.ArticlePageResponse<Accept.Html{}>>:
        comments : List<&2, Api.Comment> <- Api.attempt_ArticlePage(Accept.Html{}, List<&2, Api.Comment>, load_comments(database, Api.encode_ArticleSlug(slug), viewer))
        return Api.ArticlePage200{Article.content(slug, view, comments, Bool.not(String.is_empty(viewer)))}
    case Accept.Json{} Done{_}:
      Api.ArticleView{article, _, _} = view
      do Action.Task<Api.ArticlePageResponse<Accept.Json{}>, Api.ArticlePageResponse<Accept.Json{}>>:
        return Api.ArticlePage200{article}

def load_article(database: String, +viewer: String, +address: String) -> IO(Sql.Outcome(Maybe<&2, Api.ArticleView>)):
  do IO<Sql.Outcome(Maybe<&2, Api.ArticleView>)>:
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
    return decode_article(article)

def render_article(format: Accept.Representation, +view: Api.ArticleView, database: String, viewer: String) -> Action.Task<Api.ArticlePageResponse<format>, Api.ArticlePageResponse<format>>:
  Api.ArticleView{Api.Article{slug, _, _, _, _, _, _, _}, _, _} = view
  present(format, Api.make_ArticleSlug(slug), view, database, viewer)

def by_address(context: Controller.Context, format: Accept.Representation, address: String) -> IO(Api.ArticlePageResponse<format>):
  Controller.Context{config, session} = context
  +database = Controller.database(config)
  +viewer = Text.value_or(Session.user_id(session), "")
  Action.run(Api.ArticlePageResponse<format>, do Action.Task<Api.ArticlePageResponse<format>, Api.ArticlePageResponse<format>>:
    view : Api.ArticleView <- Api.require_ArticlePage(format, Api.ArticleView, load_article(database, viewer, address))
    render_article(format, view, database, viewer))

def action(context: Controller.Context, format: Accept.Representation, slug: Api.ArticleSlug) -> IO(Api.ArticlePageResponse<format>):
  by_address(context, format, Api.encode_ArticleSlug(slug))
