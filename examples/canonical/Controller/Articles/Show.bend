import Base
import ../../openapi.yaml as Api
import Bwf.Accept as Accept
import Bwf.Action as Action
import ../../Model/Account/Identity.bend as Identity
import Bwf.Sql as Sql
import Bwf.Controller as Controller
import Bwf.Json as Json
import Bwf.RefreshPolicy as Refresh
import Bwf.Session as Session
import ../../View/Article.bsx as Article

type ArticleKeys is Data:
  ArticleKeys{id: Sql.Id<"articles">, slug: String, legacy: Maybe<&2, String>}

def keys(id: Maybe<&2, Json.Json>, slug: Maybe<&2, Json.Json>, legacy: Maybe<&2, Json.Json>) -> Maybe<&2, ArticleKeys>:
  match id slug legacy:
    case Some{Json.Str{id}} Some{Json.Str{slug}} Some{Json.Null{}}: Some{ArticleKeys{Sql.Id{id}, slug, None{}}}
    case Some{Json.Str{id}} Some{Json.Str{slug}} Some{Json.Str{legacy}}: Some{ArticleKeys{Sql.Id{id}, slug, Some{legacy}}}
    case _ _ _: None{}

def article_keys(row: Json.Json) -> Maybe<&2, ArticleKeys>:
  +fields = row
  keys(Json.field(fields, "id"), Json.field(fields, "slug"), Json.field(fields, "legacy_id"))

def matches_address(address: String, keys: ArticleKeys) -> Bool:
  ArticleKeys{Sql.Id{id}, slug, legacy} = keys
  +target = address
  String.eq(target, id) || String.eq(target, slug) || Maybe.default(&2, Bool, Maybe.map(&2, String, Bool, value => String.eq(target, value), legacy), False{})

def should_refresh(address: String, changes: List<&2, Refresh.Change<"articles", ArticleKeys>>) -> Bool:
  Refresh.any_change(~"articles", ~ArticleKeys, ~String, ~matches_address, address, changes)

def article_rows() -> Refresh.Rows<"articles", ArticleKeys>:
  Refresh.Rows{article_keys}

def refresh_policy(format: Accept.Representation, address: String) -> Refresh.Policy:
  match format:
    case Accept.Html{}: Refresh.page_with([Refresh.filter(~"articles", ~ArticleKeys, ~article_rows(), changes => should_refresh(address, changes))])
    case Accept.Json{}: Refresh.Disabled{}

def watch(context: Controller.Context, format: Accept.Representation, slug: Api.ArticleSlug) -> Refresh.Policy:
  refresh_policy(format, Api.encode_ArticleSlug(slug))

def load_comments(database: String, key: String, viewer: Maybe<&2, Sql.Id<"users">>) -> IO(Sql.Outcome(List<&2, Api.Comment>)):
  do IO<Sql.Outcome(List<&2, Api.Comment>)>:
    comments <- sql(database) as Api.Comment """
      SELECT COALESCE(c.id::text, '') AS id, u.username, c.body, COALESCE(to_char(c.created_at, 'Mon DD, YYYY'), '') AS published,
        COALESCE(c.author_id = ${viewer}, false) AS owner
      FROM article_comments c JOIN users u ON u.id = c.author_id JOIN articles a ON a.id = c.article_id
      WHERE a.slug = ${key} ORDER BY c.id DESC
    """
    return comments

def present(format: Accept.Representation, address: Sql.Outcome(Api.ArticleSlug), view: Api.ArticleView, database: String, +viewer: Maybe<&2, Sql.Id<"users">>) -> Action.Task<Api.ArticlePageResponse<format>, Api.ArticlePageResponse<format>>:
  match format address:
    case selected Fail{_}:
      do Action.Task<Api.ArticlePageResponse<selected>, Api.ArticlePageResponse<selected>>:
        return Api.ArticlePage500{"Invalid stored article slug"}
    case Accept.Html{} Done{+slug}:
      do Action.Task<Api.ArticlePageResponse<Accept.Html{}>, Api.ArticlePageResponse<Accept.Html{}>>:
        comments : List<&2, Api.Comment> <- Api.attempt_ArticlePage(Accept.Html{}, List<&2, Api.Comment>, load_comments(database, Api.encode_ArticleSlug(slug), viewer))
        return Api.ArticlePage200{Article.content(slug, view, comments, Maybe.is_some(&2, Sql.Id<"users">, viewer))}
    case Accept.Json{} Done{_}:
      Api.ArticleView{article, _, _} = view
      do Action.Task<Api.ArticlePageResponse<Accept.Json{}>, Api.ArticlePageResponse<Accept.Json{}>>:
        return Api.ArticlePage200{article}

def load_article(database: String, +viewer: Maybe<&2, Sql.Id<"users">>, +address: String) -> IO(Sql.Outcome(Maybe<&2, Api.ArticleView>)):
  do IO<Sql.Outcome(Maybe<&2, Api.ArticleView>)>:
    article <- sql(database) as Api.ArticleView """
      SELECT a.slug AS "article.slug", a.title AS "article.title", a.description AS "article.description",
        a.body AS "article.body", u.username AS "article.author.username",
        EXISTS (SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}) AS "article.author.following",
        COALESCE(array_remove(a.tags, NULL::text), '{}'::text[]) AS "article.tagList",
        COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS "article.favoritesCount",
        EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}) AS "article.favorited",
        COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published,
        COALESCE(a.author_id = ${viewer}, false) AS owner
      FROM articles a JOIN users u ON u.id = a.author_id
      WHERE a.slug = ${address} OR a.legacy_id = ${address}
         OR a.id = CASE WHEN ${address}::text ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
                        THEN ${address}::text::uuid END
      ORDER BY (a.slug = ${address}) DESC LIMIT 1
    """
    return article

def render_article(format: Accept.Representation, +view: Api.ArticleView, database: String, viewer: Maybe<&2, Sql.Id<"users">>) -> Action.Task<Api.ArticlePageResponse<format>, Api.ArticlePageResponse<format>>:
  Api.ArticleView{Api.Article{slug, _, _, _, _, _, _, _}, _, _} = view
  present(format, Api.make_ArticleSlug(slug), view, database, viewer)

def by_address(context: Controller.Context, format: Accept.Representation, address: String) -> IO(Api.ArticlePageResponse<format>):
  Controller.Context{config, session} = context
  +database = Controller.database(config)
  +viewer = Identity.viewer(Session.user_id(session))
  Action.run(Api.ArticlePageResponse<format>, do Action.Task<Api.ArticlePageResponse<format>, Api.ArticlePageResponse<format>>:
    view : Api.ArticleView <- Api.require_ArticlePage(format, Api.ArticleView, load_article(database, viewer, address))
    render_article(format, view, database, viewer))

def action(context: Controller.Context, format: Accept.Representation, slug: Api.ArticleSlug) -> IO(Api.ArticlePageResponse<format>):
  by_address(context, format, Api.encode_ArticleSlug(slug))
