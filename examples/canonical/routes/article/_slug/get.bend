import Base
import ../../../openapi.yaml as Api
import Bwf.Accept as Accept
import Bwf.Action as Action
import Bwf.AutoRefresh as Live
import Bwf.Controller as Controller
import Bwf.Db as Db
import Bwf.Html as Html
import Bwf.RefreshPolicy as Refresh
import Bwf.Session as Session
import Bwf.Sql as Sql
import Bwf.Text as Text
import ../../../Model/Account/Identity.bend as Identity
import ../../Feed.bend as Feed

def edit_actions(+slug: Api.ArticleSlug, owner: Bool) -> Html.Html:
  match owner:
    case False{}: <></>
    case True{}:
      <>
        <ui-button><a data-slot="button" href={url("/editor/{slug}")}>Edit article</a></ui-button>
        <ui-button><button data-slot="button" data-variant="destructive" type="button" data-bwf-form-error="journal-form-error" hx-delete={url("/article/{slug}")}>Delete article</button></ui-button>
      </>

def comment_delete_button(slug: Api.ArticleSlug, target: Result<&2, &2, String, Api.DeleteCommentCommentSegment>) -> Html.Html:
  match target:
    case Fail{_}: <></>
    case Done{comment}:
      <ui-button><button data-slot="button" data-variant="destructive" type="button" hx-push-url="false" hx-target="this" hx-swap="none" data-bwf-form-error="journal-form-error" hx-delete={url("/article/{slug}/comments/{comment}")}>Delete comment</button></ui-button>

def comment_delete(slug: Api.ArticleSlug, id: String, owner: Bool) -> Html.Html:
  match owner:
    case False{}: <></>
    case True{}: comment_delete_button(slug, Api.make_DeleteCommentCommentSegment(id))

def render_comments(rows: List<&2, Api.Comment>, +slug: Api.ArticleSlug) -> Html.Html:
  match rows:
    case Nil{}: <></>
    case Api.Comment{id, +username, body, published, owner} <> rest:
      <>
        <article class="grid gap-2 py-4 wrap-anywhere">
          <section><p class="whitespace-pre-wrap">{body}</p></section>
          <footer class="flex flex-wrap items-center justify-between gap-2 text-sm text-(--ui-muted-foreground)">
            <div>{Feed.author(username)}<small class="ms-2">{published}</small></div>
            {comment_delete(slug, id, owner)}
          </footer>
        </article>
        {render_comments(rest, slug)}
      </>

def comment_submission(slug: Api.ArticleSlug, input: Api.CommentForm) -> Html.Html:
  Api.CommentForm{text} = input
  <form hx-push-url="false" hx-target="this" hx-swap="none" data-bwf-form-error="journal-form-error" data-bwf-clear-on-204="body" method="post" action={url("/article/{slug}/comments")}>
    <section class="grid gap-4">
      <ui-field data-slot="field">
        <ui-field-label id="article-body-label" data-slot="field-label"><label for="article-body">Write a comment</label></ui-field-label>
        <ui-textarea><textarea data-slot="textarea" id="article-body" name="body" rows="3" maxlength="20000" required>{text}</textarea></ui-textarea>
      </ui-field>
      <ui-button><button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">Post comment</button></ui-button>
    </section>
  </form>

def comment_form(slug: Api.ArticleSlug, signed: Bool, rejected: Maybe<&2, Html.Html>) -> Html.Html:
  match signed rejected:
    case _ Some{form}: form
    case False{} None{}: <p><a href={url("/login")}>Sign in</a> or <a href={url("/register")}>create an account</a> to leave a comment.</p>
    case True{} None{}: comment_submission(slug, Api.CommentForm{""})

def follow_author(name: Result<&2, &2, String, Api.Username>, following: Bool, owner: Bool, signed: Bool) -> Html.Html:
  match name:
    case Done{username}: Feed.follow_control(username, following, owner, signed)
    case Fail{_}: <></>

def content(+slug: Api.ArticleSlug, article: Api.ArticleView, rows: List<&2, Api.Comment>, +signed: Bool, rejected: Maybe<&2, Html.Html>) -> Html.Html:
  Api.ArticleView{Api.Article{_, +title, +description, body, Api.ArticleAuthor{+username, following}, tags, favorites_count, favorited}, published, +owner} = article
  <>
    <head>
      <title>{title}</title>
      <meta name="description" content={description} />
    </head>
    <header class="grid gap-3 wrap-anywhere">
      <h1 class="text-3xl font-semibold">{title}</h1>
      <p>{description}</p>
      <div class="flex flex-wrap items-center gap-2">
        <div>{Feed.author(username)}<small class="ms-2">{published}</small></div>
        {edit_actions(slug, owner)}
        {follow_author(Api.make_Username(username), following, owner, signed)}
        {Feed.favorite_control(slug, Api.encode_ArticleFavoritesCount(favorites_count), favorited, signed)}
      </div>
    </header>
    <div class="grid max-w-2xl gap-6">
      <div class="prose prose-neutral dark:prose-invert whitespace-pre-wrap wrap-anywhere" hx-disable="true" data-markdown="true">{body}</div>
      <div class="flex flex-wrap gap-2 empty:hidden">{Feed.tag_links(tags)}</div>
      <section class="grid gap-4">
        <h2 class="text-lg font-semibold">Comments</h2>
        {comment_form(slug, signed, rejected)}
        {render_comments(rows, slug)}
      </section>
    </div>
  </>

def id_text(value: Sql.Id<"articles">) -> String:
  Sql.Id{id} = value
  id

def matches_address(key: String, article: Db.Article) -> Bool:
  +address = key
  +row = article
  id = id_text(Db.Article.id(row))
  String.eq(address, id) || String.eq(address, Db.Article.slug(row)) ||
    Maybe.default(&2, Bool, Maybe.map(&2, String, Bool, value => String.eq(address, value), Db.Article.legacy_id(row)), False{})

def comment_matches(article: Sql.Id<"articles">, row: Db.ArticleComment) -> Bool:
  Sql.Id{id} = article
  parent = id_text(Db.ArticleComment.article_id(row))
  String.eq(id, parent)

def should_refresh(address: String, article: Sql.Id<"articles">,
                   articles: Db.change_list(Db.table.Article{}), comments: Db.change_list(Db.table.ArticleComment{}),
                   favorites: Db.change_list(Db.table.ArticleFavorite{}), users: Db.change_list(Db.table.User{}),
                   follows: Db.change_list(Db.table.Follow{})) -> Bool:
  match favorites users follows:
    case Nil{} Nil{} Nil{}:
      Db.any_change(~Db.table.Article{}, ~String, ~matches_address, address, articles) ||
        Db.any_change(~Db.table.ArticleComment{}, ~Sql.Id<"articles">, ~comment_matches, article, comments)
    case _ _ _: True{}

def article_filter(address: String, article: Sql.Id<"articles">) -> Refresh.Filter:
  Db.watch_lists([Db.table.Article{}, Db.table.ArticleComment{}, Db.table.ArticleFavorite{}, Db.table.User{}, Db.table.Follow{}],
    should_refresh(address, article))

def load_comments(key: String, viewer: Maybe<&2, Sql.Id<"users">>) -> IO(Sql.Outcome(List<&2, Api.Comment>)):
  do IO<Sql.Outcome(List<&2, Api.Comment>)>:
    comments <- sql as Api.Comment """
      SELECT COALESCE(c.id::text, '') AS id, u.username, c.body, COALESCE(to_char(c.created_at, 'Mon DD, YYYY'), '') AS published,
        COALESCE(c.author_id = ${viewer}, false) AS owner
      FROM article_comments c JOIN users u ON u.id = c.author_id JOIN articles a ON a.id = c.article_id
      WHERE a.slug = ${key} ORDER BY c.id DESC
    """
    return comments

def present(format: Accept.Representation, address: Sql.Outcome(Api.ArticleSlug), view: Api.ArticleView, +viewer: Maybe<&2, Sql.Id<"users">>, rejected: Maybe<&2, Html.Html>) -> Action.Task<Api.ArticlePageResponse<format>, Api.ArticlePageResponse<format>>:
  match format address:
    case selected Fail{_}:
      do Action.Task<Api.ArticlePageResponse<selected>, Api.ArticlePageResponse<selected>>:
        return Api.ArticlePage500{"Invalid stored article slug"}
    case Accept.Html{} Done{+slug}:
      do Action.Task<Api.ArticlePageResponse<Accept.Html{}>, Api.ArticlePageResponse<Accept.Html{}>>:
        comments : List<&2, Api.Comment> <- Api.attempt_ArticlePage(Accept.Html{}, List<&2, Api.Comment>, load_comments(Api.encode_ArticleSlug(slug), viewer))
        return Api.ArticlePage200{content(slug, view, comments, Maybe.is_some(&2, Sql.Id<"users">, viewer), rejected)}
    case Accept.Json{} Done{_}:
      Api.ArticleView{article, _, _} = view
      do Action.Task<Api.ArticlePageResponse<Accept.Json{}>, Api.ArticlePageResponse<Accept.Json{}>>:
        return Api.ArticlePage200{article}

def load_article(+viewer: Maybe<&2, Sql.Id<"users">>, +address: String) -> IO(Sql.Outcome(Maybe<&2, Api.ArticleView>)):
  do IO<Sql.Outcome(Maybe<&2, Api.ArticleView>)>:
    article <- sql as Api.ArticleView """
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

def render_article(format: Accept.Representation, +view: Api.ArticleView, viewer: Maybe<&2, Sql.Id<"users">>, rejected: Maybe<&2, Html.Html>) -> Action.Task<Api.ArticlePageResponse<format>, Api.ArticlePageResponse<format>>:
  Api.ArticleView{Api.Article{slug, _, _, _, _, _, _, _}, _, _} = view
  present(format, Api.make_ArticleSlug(slug), view, viewer, rejected)

def load_view(+viewer: Maybe<&2, Sql.Id<"users">>, format: Accept.Representation, address: String, rejected: Maybe<&2, Html.Html>) -> IO(Api.ArticlePageResponse<format>):
  Action.run(Api.ArticlePageResponse<format>, do Action.Task<Api.ArticlePageResponse<format>, Api.ArticlePageResponse<format>>:
    view : Api.ArticleView <- Api.require_ArticlePage(format, Api.ArticleView, load_article(viewer, address))
    render_article(format, view, viewer, rejected))

def load(context: Controller.Context, format: Accept.Representation, address: String) -> IO(Api.ArticlePageResponse<format>):
  Controller.Context{_, session} = context
  load_view(Identity.viewer(Session.user_id(session)), format, address, None{})

def html(context: Controller.Context, +address: String) -> IO(Api.ArticlePageResponse<Accept.Html{}>):
  Action.run(Api.ArticlePageResponse<Accept.Html{}>, do Action.Task<Api.ArticlePageResponse<Accept.Html{}>, Api.ArticlePageResponse<Accept.Html{}>>:
    id : Sql.Id<"articles"> <- Api.require_ArticlePage(Accept.Html{}, Sql.Id<"articles">, do IO<Sql.Outcome(Maybe<&2, Sql.Id<"articles">>)>:
      result <- sql """
        SELECT id FROM articles WHERE slug = ${address} OR legacy_id = ${address} OR id::text = ${address}
        ORDER BY (slug = ${address}) DESC LIMIT 1
      """
      return result)
    Action.Task{do IO<Result<&1, &1, Api.ArticlePageResponse<Accept.Html{}>, Api.ArticlePageResponse<Accept.Html{}>>>:
      reply : Api.ArticlePageResponse<Accept.Html{}> <- Live.autoRefreshWith(Api.ArticlePageResponse<Accept.Html{}>,
        article_filter(address, id), Api.ArticlePageUnchanged{}, load(context, Accept.Html{}, address))
      return Done{reply}})

def by_address(context: Controller.Context, format: Accept.Representation, address: String) -> IO(Api.ArticlePageResponse<format>):
  match format:
    case Accept.Html{}: html(context, address)
    case Accept.Json{}: load(context, Accept.Json{}, address)

def action(context: Controller.Context, format: Accept.Representation, slug: Api.ArticleSlug) -> IO(Api.ArticlePageResponse<format>):
  by_address(context, format, Api.encode_ArticleSlug(slug))
