import Base
import ../../../Gen/Types.bend as Gen
import ../../../Gen/Messages.bend as GenMessages

import bend-web-framework@0.1.2.0/Accept.bend as Accept
import bend-web-framework@0.1.2.0/Action.bend as Action
import bend-web-framework@0.1.2.0/AutoRefresh.bend as Live
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/RefreshPolicy.bend as Refresh
import bend-web-framework@0.1.2.0/Session.bend as Session
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Text.bend as Text

import bend-web-framework@0.1.2.0/Form.bend as Form
import ../../../Model/Article/Draft.bend as Draft
import ../../../components/Feed.bend as Feed

def edit_actions(+slug: Gen.ArticleSlug, owner: Bool) -> Html.Html:
  match owner:
    case False{}: <></>
    case True{}:
      <>
        <ui-button><a data-slot="button" href={url("/editor/{slug}")}>Edit article</a></ui-button>
        <ui-button>
          <button
            data-slot="button"
            data-variant="destructive"
            type="button"
            data-bwf-form-error="journal-form-error"
            hx-delete={url("/article/{slug}")}
          >Delete article</button>
        </ui-button>
      </>

def comment_delete(slug: Gen.ArticleSlug, comment: Gen.ArticleCommentId, owner: Bool) -> Html.Html:
  match owner:
    case False{}: <></>
    case True{}:
      <ui-button>
        <button
          data-slot="button"
          data-variant="destructive"
          type="button"
          hx-push-url="false"
          hx-target="this"
          hx-swap="none"
          data-bwf-form-error="journal-form-error"
          hx-delete={url("/article/{slug}/comments/{comment}")}
        >Delete comment</button>
      </ui-button>

def render_comments(rows: List<&2, Gen.Comment>, +slug: Gen.ArticleSlug) -> Html.Html:
  match rows:
    case Nil{}: <></>
    case Gen.Comment{id, +username, Gen.ArticleCommentBody{body, _}, published, owner} <> rest:
      <>
        <article class="grid gap-2 py-4 wrap-anywhere">
          <section><p class="whitespace-pre-wrap">{body}</p></section>
          <footer
            class="flex flex-wrap items-center justify-between gap-2 text-sm text-(--ui-muted-foreground)"
          >
            <div>
              {Feed.author(username)}
              <small class="ms-2">{published}</small>
            </div>
            {comment_delete(slug, id, owner)}
          </footer>
        </article>
        {render_comments(rest, slug)}
      </>

def comment_message(reason: Form.Reason<Gen.CommentFormBodyError, Draft.Blank>) -> GenMessages.Message:
  match reason:
    case Form.Broken{Form.Missing{}}: GenMessages.RequiredField{}
    case Form.Broken{Form.Duplicate{}}: GenMessages.DuplicateField{}
    case Form.Broken{Form.Malformed{}}: GenMessages.InvalidValue{}
    case Form.Broken{Form.Constraint{Gen.CommentFormBodyTooShort{_}}}: GenMessages.EnterComment{}
    case Form.Broken{Form.Constraint{Gen.CommentFormBodyTooLong{n}}}: GenMessages.TooLong{n}
    case Form.Denied{Draft.Blank{}}: GenMessages.EnterComment{}

def comment_error(locale: GenMessages.Locale, status: Form.Status<Gen.CommentFormBodyError, Draft.Blank>) -> Maybe<&2, String>:
  match status:
    case Form.Failed{reason}: Some{GenMessages.translate(locale, comment_message(reason))}
    case _: None{}

def comment_form(locale: GenMessages.Locale, slug: Gen.ArticleSlug, signed: Bool, form: Gen.CommentView<Draft.CommentBusinessError>) -> Html.Html:
  match signed:
    case False{}: <p>
      <a href={url("/login")}>Sign in</a> or <a href={url("/register")}>create an account</a> to leave a comment.</p>
    case True{}:
      Gen.CommentView{+field} = form
      Form.Field{_, status} = field
      +error = comment_error(locale, status)
      <form
        hx-push-url="false"
        hx-target="this"
        hx-swap="none"
        data-bwf-form-error="journal-form-error"
        data-bwf-clear-on-204="body"
        method="post"
        action={url("/article/{slug}/comments")}
      >
        <section class="grid gap-4">
          <ui-field data-slot="field">
            <ui-field-label id="article-body-label" data-slot="field-label">
              <label for="article-body">Write a comment</label>
            </ui-field-label>
            <ui-textarea><textarea data-slot="textarea" id="article-body" name="body" rows="3">{Form.value(~Gen.CommentFormBodyError, ~Draft.Blank, field)}</textarea></ui-textarea>
            {@Text.choose(Html.Html, Maybe.is_none(&2, String, error), <></>,
              <ui-field-error id="error-body" data-slot="field-error" data-bwf-error-for="body" match="true" role="alert">
                {Text.value_or(error, "")}
              </ui-field-error>)}
          </ui-field>
          <ui-button>
            <button data-slot="button" data-variant="solid" type="submit" class="justify-self-start">Post comment</button>
          </ui-button>
        </section>
      </form>

def content(+slug: Gen.ArticleSlug, article: Gen.ArticleView, rows: List<&2, Gen.Comment>, +signed: Bool, submission: Html.Html) -> Html.Html:
  Gen.ArticleView{Gen.ArticleDetails{_, Gen.ArticleTitle{+title, _}, Gen.ArticleDescription{+description, _}, Gen.ArticleBody{body, _}, Gen.ArticleAuthor{+username, following}, tags, favorites_count, favorited}, published, +owner} = article
  <>
    <head>
      <title>{title}</title>
      <meta name="description" content={description} />
    </head>
    <header class="grid gap-3 wrap-anywhere">
      <h1 class="text-3xl font-semibold">{title}</h1>
      <p>{description}</p>
      <div class="flex flex-wrap items-center gap-2">
        <div>
          {Feed.author(username)}
          <small class="ms-2">{published}</small>
        </div>
        {edit_actions(slug, owner)}{Feed.follow_control(username, following, owner, signed)}{Feed.favorite_control(slug, Gen.encode_ArticleFavoritesCount(favorites_count), favorited, signed)}
      </div>
    </header>
    <div class="grid max-w-2xl gap-6">
      <div
        class="prose prose-neutral dark:prose-invert whitespace-pre-wrap wrap-anywhere"
        hx-disable="true"
        data-markdown="true"
      >
        {body}
      </div>
      <div class="flex flex-wrap gap-2 empty:hidden">{Feed.tag_links(tags)}</div>
      <section class="grid gap-4">
        <h2 class="text-lg font-semibold">Comments</h2>
        {submission}{render_comments(rows, slug)}
      </section>
    </div>
  </>

def id_text(value: Gen.ArticleId) -> String:
  Sql.Id{id, _} = value
  id

def matches_address(address: String, slug: Gen.ArticleSlug) -> Bool:
  Gen.ArticleSlug{value, _} = slug
  String.eq(address, value)

def comment_matches(article: Gen.ArticleId, row: Gen.ArticleComment) -> Bool:
  Sql.Id{id, _} = article
  parent = id_text(Gen.ArticleComment.article_id(row))
  String.eq(id, parent)

def should_refresh(address: String, article: Gen.ArticleId,
  articles: Gen.change_list(Gen.table.Article{}), comments: Gen.change_list(Gen.table.ArticleComment{}),
  favorites: Gen.change_list(Gen.table.ArticleFavorite{}), users: Gen.change_list(Gen.table.User{}),
  follows: Gen.change_list(Gen.table.Follow{})) -> Bool:
  match favorites users follows:
    case Nil{} Nil{} Nil{}:
      Gen.any_change(~Gen.table.Article{}, ~String, ~(key => row => matches_address(key, Gen.Article.slug(row))), address, articles) ||
        Gen.any_change(~Gen.table.ArticleComment{}, ~Gen.ArticleId, ~comment_matches, article, comments)
    case _ _ _: True{}

def article_filter(slug: Gen.ArticleSlug, article: Gen.ArticleId) -> Refresh.Filter:
  Gen.ArticleSlug{address, _} = slug
  Gen.watch_lists([Gen.table.Article{}, Gen.table.ArticleComment{}, Gen.table.ArticleFavorite{}, Gen.table.User{}, Gen.table.Follow{}],
    should_refresh(address, article))

def present(format: Accept.Representation, +view: Gen.ArticleView, +viewer: Maybe<&2, Gen.UserId>, submission: Html.Html) -> Action.Task<Gen.ArticlePageResponse<format>, Gen.ArticlePageResponse<format>>:
  match format:
    case Accept.Html{}:
      Gen.ArticleView{article, _, _} = view
      Gen.ArticleDetails{+slug, _, _, _, _, _, _, _} = article
      do Action.Task<Gen.ArticlePageResponse<Accept.Html{}>, Gen.ArticlePageResponse<Accept.Html{}>>:
        comments <- sql as Gen.Comment """
          SELECT
            c.id,
            u.username,
            c.body,
            COALESCE(to_char(c.created_at, 'Mon DD, YYYY'), '') AS published,
            COALESCE(c.author_id = ${viewer}, false) AS owner
          FROM article_comments c
          JOIN users u ON u.id = c.author_id
          JOIN articles a ON a.id = c.article_id
          WHERE a.slug = ${slug}
          ORDER BY c.id DESC
        """
        return Gen.ArticlePage200{content(slug, view, comments, Maybe.is_some(&2, Gen.UserId, viewer), submission)}
    case Accept.Json{}:
      Gen.ArticleView{article, _, _} = view
      do Action.Task<Gen.ArticlePageResponse<Accept.Json{}>, Gen.ArticlePageResponse<Accept.Json{}>>:
        return Gen.ArticlePage200{article}

def load_view(+viewer: Maybe<&2, Gen.UserId>, format: Accept.Representation, +address: Gen.ArticleSlug, submission: Html.Html) -> Action.Task<Gen.ArticlePageResponse<format>>:
  do Action.Task:
    view <- sql as Gen.ArticleView """
      SELECT
        a.slug AS "article.slug",
        a.title AS "article.title",
        a.description AS "article.description",
        a.body AS "article.body",
        u.username AS "article.author.username",
        EXISTS (
          SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}
        ) AS "article.author.following",
        COALESCE(array_remove(a.tags, NULL::text), '{}'::text[]) AS "article.tagList",
        COALESCE(
          (SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id),
          0
        ) AS "article.favoritesCount",
        EXISTS (
          SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}
        ) AS "article.favorited",
        COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published,
        COALESCE(a.author_id = ${viewer}, false) AS owner
      FROM articles a
      JOIN users u ON u.id = a.author_id
      WHERE a.slug = ${address}
      LIMIT 1
    """
    present(format, view, viewer, submission)

def html(viewer: Maybe<&2, Gen.UserId>, +address: Gen.ArticleSlug, submission: Html.Html) -> Action.Task<Gen.ArticlePageResponse<Accept.Html{}>>:
  -R = Gen.ArticlePageResponse<Accept.Html{}>
  do Action.Task:
    id <- sql """
      SELECT id
      FROM articles
      WHERE slug = ${address}
    """
    Action.Task{do IO<Result<&1, &1, R, R>>:
      reply : R <- Live.autoRefreshWith(R,
        article_filter(address, id), Gen.ArticlePageUnchanged{}, load_view(viewer, Accept.Html{}, address, submission))
      return Done{reply}}

def action(locale: GenMessages.Locale, context: Controller.Context, format: Accept.Representation,
           +slug: Gen.ArticleSlug, form: Gen.CommentView<Draft.CommentBusinessError>) -> IO(Gen.ArticlePageResponse<format>):
  Controller.Context{_, session} = context
  match format:
    case Accept.Html{}:
      +viewer = Session.user_id(session)
      html(viewer, slug, comment_form(locale, slug, Maybe.is_some(&2, Gen.UserId, viewer), form))
    case Accept.Json{}: load_view(Session.user_id(session), Accept.Json{}, slug, <></>)
