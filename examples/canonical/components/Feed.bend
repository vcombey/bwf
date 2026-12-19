import Base
import ../Gen/Types.bend as Gen

import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Html.bend as Html

def tag_links(tags: List<&2, String>) -> Html.Html:
  match tags:
    case Nil{}: <></>
    case "" <> rest: tag_links(rest)
    case +tag <> rest:
      selected = {Some{tag} : Maybe<&2, String>}
      <>
        <ui-button>
          <a
            data-slot="button"
            class="max-w-full whitespace-normal wrap-anywhere"
            href={url("/?tag={selected}")}
          >
            {tag}
          </a>
        </ui-button>
        {tag_links(rest)}
      </>

def favorite_control(+slug: Gen.ArticleSlug, count: String, mine: Bool, signed_in: Bool) -> Html.Html:
  match mine signed_in:
    case _ False{}: <ui-button>
      <a data-slot="button" href={url("/login")} aria-label="Sign in to favorite">
        {"♡ " ++ count}
      </a>
    </ui-button>
    case True{} True{}:
      <ui-button>
        <button
          data-slot="button"
          data-variant="solid"
          type="button"
          hx-push-url="false"
          hx-target="this"
          hx-swap="none"
          data-bwf-form-error="journal-form-error"
          hx-delete={url("/article/{slug}/favorite")}
          aria-label="Remove favorite"
        >
          {"♥ " ++ count}
        </button>
      </ui-button>
    case False{} True{}:
      <form
        hx-push-url="false"
        hx-target="this"
        hx-swap="none"
        data-bwf-form-error="journal-form-error"
        method="post"
        action={url("/article/{slug}/favorite")}
      >
        <ui-button>
          <button data-slot="button" type="submit" aria-label="Favorite article">{"♡ " ++ count}</button>
        </ui-button>
      </form>

def follow_control(+username: Gen.Username, following: Bool, owner: Bool, signed_in: Bool) -> Html.Html:
  match following owner signed_in:
    case _ True{} _: <ui-button><a data-slot="button" href={url("/settings")}>Edit profile</a></ui-button>
    case _ False{} False{}: <ui-button>
      <a data-slot="button" href={url("/login")}>
        {"Follow " ++ Gen.encode_Username(username)}
      </a>
    </ui-button>
    case True{} False{} True{}:
      <ui-button>
        <button
          data-slot="button"
          data-variant="solid"
          type="button"
          hx-push-url="false"
          hx-target="this"
          hx-swap="none"
          data-bwf-form-error="journal-form-error"
          hx-delete={url("/profile/{username}/follow")}
        >
          {"Unfollow " ++ Gen.encode_Username(username)}
        </button>
      </ui-button>
    case False{} False{} True{}:
      <form
        hx-push-url="false"
        hx-target="this"
        hx-swap="none"
        data-bwf-form-error="journal-form-error"
        method="post"
        action={url("/profile/{username}/follow")}
      >
        <ui-button>
          <button data-slot="button" type="submit">
            {"Follow " ++ Gen.encode_Username(username)}
          </button>
        </ui-button>
      </form>

def author(+username: Gen.Username) -> Html.Html:
  <a href={url("/profile/{username}")}>{Gen.encode_Username(username)}</a>

def page_index(number: Maybe<&2, Gen.PageNumber>) -> U32:
  match number:
    case None{}: 0
    case Some{Gen.PageNumber{n, _}}: n

def card(article: Gen.ArticleSummary, signed_in: Bool) -> Html.Html:
  Gen.ArticleSummary{+slug, Gen.ArticleTitle{title, _}, Gen.ArticleDescription{description, _}, username, tags, favorites_count, favorited, published} = article
  <article class="grid gap-2 py-4 wrap-anywhere">
    <header
      class="flex flex-wrap items-center justify-between gap-2 text-sm text-(--ui-muted-foreground)"
    >
      <div>
        {author(username)}
        <small class="ms-2">{published}</small>
      </div>
      {favorite_control(slug, Gen.encode_ArticleFavoritesCount(favorites_count), favorited, signed_in)}
    </header>
    <section>
      <h2 class="text-lg font-semibold"><a href={url("/article/{slug}")}>{title}</a></h2>
      <p>{description}</p>
    </section>
    <footer class="flex flex-wrap gap-2 empty:hidden">{tag_links(tags)}</footer>
  </article>

def cards(rows: List<&2, Gen.ArticleSummary>, +signed_in: Bool, fuel: Nat) -> Html.Html:
  match rows fuel:
    case row <> rest 1n+n: <>{card(row, signed_in)}{cards(rest, signed_in, n)}</>
    case _ _: <></>

type Source is Data:
  Home{tag: Maybe<&2, String>, feed: Maybe<&2, Gen.FeedFilter>}
  Profile{username: Gen.Username, favorites: Bool}

def page_url(source: Source, page: Maybe<&2, Gen.PageNumber>) -> String:
  match source:
    case Home{tag, feed}: url("/?{tag}&{feed}&{page}")
    case Profile{username, True{}}: url("/profile/{username}/favorites?{page}")
    case Profile{username, False{}}: url("/profile/{username}?{page}")

def feed_url(source: Source, page: Maybe<&2, Gen.PageNumber>) -> String:
  match source:
    case Home{tag, feed}: url("/feed?{tag}&{feed}&{page}")
    case Profile{username, True{}}:
      favorites : Maybe<&2, Bool> = Some{True{}}
      url("/profile/{username}/feed?{page}&{favorites}")
    case Profile{username, False{}}: url("/profile/{username}/feed?{page}")

def page_link(+source: Source, page: U32, number: Result<&2, &2, String, Gen.PageNumber>, label: String) -> Html.Html:
  match number:
    case Done{+n}:
      +href = page_url(source, Some{n})
      <ui-pagination-item>
        <ui-pagination-link page={U32.show(U32.add(page, 1))}>
          <a
            data-slot="pagination-link"
            hx-target="#article-feed"
            hx-swap="outerHTML"
            hx-get={feed_url(source, Some{n})}
            hx-push-url={href}
            href={href}
          >
            {label}
          </a>
        </ui-pagination-link>
      </ui-pagination-item>
    case Fail{_}: <></>

def previous(+source: Source, +page: U32) -> Html.Html:
  +position = U32.sub(page, 1)
  Text.choose(Html.Html, U32.is_eq(page, 0), <></>,
    page_link(source, position, Gen.make_PageNumber(position), "Previous"))

def next(+source: Source, page: U32, more: Bool) -> Html.Html:
  match more:
    case True{}:
      +position = U32.add(page, 1)
      page_link(source, position, Gen.make_PageNumber(position), "Next")
    case False{}: <></>

def pagination(+source: Source, +page: U32, +more: Bool) -> Html.Html:
  count = U32.add(page, Text.choose(U32, more, 2, 1))
  Text.choose(Html.Html, U32.is_eq(page, 0) && Bool.not(more), <></>,
    <ui-pagination aria-label="Pagination" page={U32.show(U32.add(page, 1))} page-count={U32.show(count)}>
      <ui-pagination-list data-slot="pagination-list">
        {previous(source, page)}{next(source, page, more)}
      </ui-pagination-list>
    </ui-pagination>)

def entries(rows: List<&2, Gen.ArticleSummary>, signed_in: Bool) -> Html.Html:
  match rows:
    case Nil{}: <p class="py-4 text-(--ui-muted-foreground)">There are no articles here yet.</p>
    case _:
      <div class="divide-y divide-(--ui-border)">{cards(rows, signed_in, 10n)}</div>


def list(source: Source, +rows: List<&2, Gen.ArticleSummary>, signed_in: Bool, page: U32) -> Html.Html:
  +more = Nat.is_gt(List.length(&2, Gen.ArticleSummary, rows), 10n)
  <div id="article-feed">{entries(rows, signed_in)}{pagination(source, page, more)}</div>
