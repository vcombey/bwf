import Base
import ../openapi.yaml as Api
import Bwf.Text as Text
import Bwf.Html as Html

def tag_links(tags: List<&2, String>) -> Html.Html:
  match tags:
    case Nil{}: <></>
    case "" <> rest: tag_links(rest)
    case +tag <> rest:
      selected = {Some{tag} : Maybe<&2, String>}
      <><ui-button><a data-slot="button" class="max-w-full whitespace-normal wrap-anywhere" href={url("/?tag={selected}")}>{tag}</a></ui-button>{tag_links(rest)}</>

def favorite_control(+slug: Api.ArticleSlug, count: String, mine: Bool, signed_in: Bool) -> Html.Html:
  match mine signed_in:
    case _ False{}: <ui-button><a data-slot="button" href={url("/login")} aria-label="Sign in to favorite">{"♡ " ++ count}</a></ui-button>
    case True{} True{}:
      <ui-button><button data-slot="button" data-variant="solid" type="button" hx-push-url="false" hx-target="this" hx-swap="none" data-bwf-form-error="journal-form-error" hx-delete={url("/article/{slug}/favorite")} aria-label="Remove favorite">{"♥ " ++ count}</button></ui-button>
    case False{} True{}:
      <form hx-push-url="false" hx-target="this" hx-swap="none" data-bwf-form-error="journal-form-error" method="post" action={url("/article/{slug}/favorite")}>
        <ui-button><button data-slot="button" type="submit" aria-label="Favorite article">{"♡ " ++ count}</button></ui-button>
      </form>

def favorite_article(article: Result<&2, &2, String, Api.ArticleSlug>, favorites_count: String, mine: Bool, signed: Bool) -> Html.Html:
  match article:
    case Done{slug}: favorite_control(slug, favorites_count, mine, signed)
    case Fail{_}: <></>

def follow_control(+username: Api.Username, following: Bool, owner: Bool, signed_in: Bool) -> Html.Html:
  match following owner signed_in:
    case _ True{} _: <ui-button><a data-slot="button" href={url("/settings")}>Edit profile</a></ui-button>
    case _ False{} False{}: <ui-button><a data-slot="button" href={url("/login")}>{"Follow " ++ Api.encode_Username(username)}</a></ui-button>
    case True{} False{} True{}:
      <ui-button><button data-slot="button" data-variant="solid" type="button" hx-push-url="false" hx-target="this" hx-swap="none" data-bwf-form-error="journal-form-error" hx-delete={url("/profile/{username}/follow")}>{"Unfollow " ++ Api.encode_Username(username)}</button></ui-button>
    case False{} False{} True{}:
      <form hx-push-url="false" hx-target="this" hx-swap="none" data-bwf-form-error="journal-form-error" method="post" action={url("/profile/{username}/follow")}>
        <ui-button><button data-slot="button" type="submit">{"Follow " ++ Api.encode_Username(username)}</button></ui-button>
      </form>

def author_link(result: Result<&2, &2, String, Api.Username>, label: String) -> Html.Html:
  match result:
    case Done{username}: <a href={url("/profile/{username}")}>{label}</a>
    case Fail{_}: <span>{label}</span>

def author(+name: String) -> Html.Html:
  author_link(Api.make_Username(name), name)

def article_link(result: Result<&2, &2, String, Api.ArticleSlug>, title: String) -> Html.Html:
  match result:
    case Done{slug}: <a href={url("/article/{slug}")}>{title}</a>
    case Fail{_}: <span>{title}</span>

def card(article: Api.ArticleView, signed_in: Bool) -> Html.Html:
  Api.ArticleView{Api.Article{+slug, title, description, _, Api.ArticleAuthor{username, _}, tags, favorites_count, favorited}, published, _} = article
  <article class="grid gap-2 py-4 wrap-anywhere">
    <header class="flex flex-wrap items-center justify-between gap-2 text-sm text-(--ui-muted-foreground)">
      <div>{author(username)}<small class="ms-2">{published}</small></div>
      {favorite_article(Api.make_ArticleSlug(slug), Api.encode_ArticleFavoritesCount(favorites_count), favorited, signed_in)}
    </header>
    <section>
      <h2 class="text-lg font-semibold">{article_link(Api.make_ArticleSlug(slug), title)}</h2>
      <p>{description}</p>
    </section>
    <footer class="flex flex-wrap gap-2 empty:hidden">{tag_links(tags)}</footer>
  </article>

def cards(rows: List<&2, Api.ArticleView>, +signed_in: Bool, fuel: Nat) -> Html.Html:
  match rows fuel:
    case row <> rest 1n+n: <>{card(row, signed_in)}{cards(rest, signed_in, n)}</>
    case _ _: <></>

def page_url_at(destination: Api.Destination, +page: Maybe<&2, Api.PageNumber>) -> String:
  match destination:
    case Api.ToHome{tag, filter, _}: url("/?{tag}&feed={filter}&{page}")
    case Api.ToProfile{username, _}: url("/profile/{username}?{page}")
    case Api.ToProfileFavorites{username, _}: url("/profile/{username}/favorites?{page}")
    case other: Api.location(other)

def page_url(destination: Api.Destination, number: Api.PageNumber) -> String:
  page_url_at(destination, Some{number})

def page_link(destination: Api.Destination, page: U32, number: Result<&2, &2, String, Api.PageNumber>, label: String) -> Html.Html:
  match number:
    case Done{n}:
      <ui-pagination-item>
        <ui-pagination-link page={U32.show(U32.add(page, 1))}>
          <a data-slot="pagination-link" hx-target="#article-feed" hx-swap="outerHTML" hx-push-url="true" href={page_url(destination, n)}>{label}</a>
        </ui-pagination-link>
      </ui-pagination-item>
    case Fail{_}: <></>

def previous(+destination: Api.Destination, +page: U32) -> Html.Html:
  +position = U32.sub(page, 1)
  Text.choose(Html.Html, U32.is_eq(page, 0), <></>,
    page_link(destination, position, Api.make_PageNumber(position), "Previous"))

def next(+destination: Api.Destination, page: U32, more: Bool) -> Html.Html:
  match more:
    case True{}:
      +position = U32.add(page, 1)
      page_link(destination, position, Api.make_PageNumber(position), "Next")
    case False{}: <></>

def pagination(+destination: Api.Destination, +page: U32, +more: Bool) -> Html.Html:
  count = U32.add(page, Text.choose(U32, more, 2, 1))
  Text.choose(Html.Html, U32.is_eq(page, 0) && Bool.not(more), <></>,
    <ui-pagination aria-label="Pagination" page={U32.show(U32.add(page, 1))} page-count={U32.show(count)}>
      <ui-pagination-list data-slot="pagination-list">
        {previous(destination, page)}{next(destination, page, more)}
      </ui-pagination-list>
    </ui-pagination>)

def entries(rows: List<&2, Api.ArticleView>, signed_in: Bool) -> Html.Html:
  match rows:
    case Nil{}: <p class="py-4 text-(--ui-muted-foreground)">There are no articles here yet.</p>
    case _:
      <div class="divide-y divide-(--ui-border)">{cards(rows, signed_in, 10n)}</div>


def list(destination: Api.Destination, +rows: List<&2, Api.ArticleView>, signed_in: Bool, page: U32) -> Html.Html:
  +more = Nat.is_gt(List.length(&2, Api.ArticleView, rows), 10n)
  <div id="article-feed">{entries(rows, signed_in)}{pagination(destination, page, more)}</div>
