import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text
import ./Guide.openapi.yaml as Api
import ./Browser.bend as Browser
import ./Catalog.bend as Catalog
import ./HtmlExample.bend as Example
import ./View.bend as View

type Results is Data:
  Results{term: String, page: U32, pages: U32, total: Nat, items: List<&2, Html.Html>}

def search(query: Api.BrowseQuery) -> Results:
  Api.BrowseQuery{needle, number} = query
  +term = String.trim(Text.value_or(needle, ""))
  +matches = View.results(False{}, String.to_lower(term), View.all_chapters(Catalog.parts(False{})))
  +total = List.length(&2, Html.Html, matches)
  +batch = {4 : U32}
  +count = U32.div(U32.add(U32.from_nat(total), U32.sub(batch, 1)), batch)
  +pages = Text.choose(U32, U32.is_eq(count, 0), 1, count)
  +requested = Maybe.default(&2, U32, Maybe.map(&2, Api.BrowsePage, U32, \{Api.BrowsePage: value => _ => value}, number), 1)
  +page = Text.choose(U32, U32.is_gt(requested, pages), pages, requested)
  offset = U32.to_nat(U32.mul(U32.sub(page, 1), batch))
  Results{term, page, pages, total, List.take(&2, Html.Html, List.drop(&2, Html.Html, matches, offset), U32.to_nat(batch))}

def count_label(+count: Nat) -> String:
  Nat.show(count) ++ Text.choose(String, Nat.is_eq(count, 1n), " chapter", " chapters")

def search_trigger() -> String:
  "input delay:300ms, submit"

def search_form(term: String) -> Html.Html:
  +action = url("/browse") ++ "#htmx"
  <form class="htmx-search" method="get" action={action} hx-get={action}
    hx-trigger={search_trigger()} hx-target="#htmx-results"
    hx-swap="outerHTML show:none" hx-push-url="true" hx-indicator="#htmx-loading">
    <div class="htmx-search-label">
      <label for="htmx-query">Search the guide</label>
      <span id="htmx-loading" class="htmx-indicator" role="status">Searching…</span>
    </div>
    <input id="htmx-query" data-animation-trigger type="search" name="q" value={term} placeholder="Try HTMX or SQL" />
  </form>

def more_trigger(href: String, fallback: Html.Html) -> Html.Html:
  <li class="htmx-more" hx-get={href} hx-trigger="intersect once root:#htmx-results"
    hx-swap="outerHTML" hx-sync="#htmx-demo:abort">{fallback}</li>

def next_link(+term: String, number: Result<&2, &2, String, Api.BrowsePage>) -> Html.Html:
  match number:
    case Fail{_}: <></>
    case Done{page}:
      q = Text.choose(Maybe<&2, String>, String.is_empty(term), None{}, Some{term})
      number : Maybe<&2, Api.BrowsePage> = Some{page}
      +href = url("/browse?{q}&page={number}")
      more_trigger(href, <noscript><a href={href ++ "#htmx"}>Load more chapters</a></noscript>)

def rows(results: Results) -> Html.Html:
  Results{term, +page, pages, _, items} = results
  <>{@Html.Fragment{items}}{@Text.choose(Html.Html, U32.is_lt(page, pages),
    next_link(term, Api.make_BrowsePage(U32.add(page, 1))), <></>)}</>

def chapters(+results: Results) -> Html.Html:
  Results{_, _, _, total, _} = results
  match total:
    case 0n: <p class="htmx-empty">No chapters match this search.</p>
    case 1n+_: <ul class="htmx-chapters" lang="en">{rows(results)}</ul>

def region(+results: Results) -> Html.Html:
  Results{term, _, _, _, _} = results
  <div id="htmx-results" data-query={term} tabindex="0" role="region" aria-label="Search results">
    {chapters(results)}
  </div>

def demo(+results: Results) -> Html.Html:
  Results{+term, _, _, total, _} = results
  query = Text.choose(Maybe<&2, String>, String.is_empty(term), None{}, Some{term})
  <div class="example htmx-demo" id="htmx-demo" data-feature-animation data-animation-duration="4400" hx-sync="this:replace">
    {Browser.header(<>BWF Guide</>, url("/browse?q={query}"), "#htmx", "Open the guide search in a new tab")}
    {search_form(term)}
    {region(results)}
    <p class="htmx-demo-foot"><span>Scroll for more chapters ↓</span><span id="htmx-guide-count" role="status">{count_label(total)}</span></p>
  </div>

def static_demo() -> Html.Html:
  +items = View.static_results(False{}, View.all_chapters(Catalog.parts(False{})))
  <div class="example htmx-demo" id="htmx-demo" data-static-search>
    {Browser.header(<>BWF Guide</>, url("/recherche"), "", "Open the guide search in a new tab")}
    <form class="htmx-search" method="get" action={url("/recherche")}>
      <div class="htmx-search-label"><label for="htmx-query">Search the guide</label></div>
      <input id="htmx-query" type="search" name="q" placeholder="Try HTMX or SQL" />
    </form>
    <div id="htmx-results" tabindex="0" role="region" aria-label="Search results">
      <ul class="htmx-chapters" lang="en">{@Html.Fragment{items}}</ul>
      <p class="htmx-empty" data-search-empty hidden>No chapters match this search.</p>
    </div>
    <p class="htmx-demo-foot"><span>Scroll for more chapters ↓</span><span id="htmx-guide-count" data-search-count role="status">{count_label(List.length(&2, Html.Html, items))}</span></p>
  </div>

def count_update(count: String) -> Html.Html:
  <span id="htmx-guide-count" hx-swap-oob="innerHTML">{count}</span>

def fragment(+results: Results) -> Html.Html:
  Results{_, page, _, total, _} = results
  match page:
    case 1: <>{region(results)}{count_update(count_label(total))}</>
    case _: rows(results)

def initial_search_trigger() -> String:
  "load, " ++ search_trigger()

def htmx_example() -> Html.Html:
  page : Maybe<&2, Api.BrowsePage> = Some{Api.BrowsePage{2, Unit{}}}
  <pre tabindex="0" aria-label="HTMX search and pagination"><code data-language="html">{"<div id=\"htmx-demo\" hx-sync=\"this:replace\">\n" ++
    "  <form method=\"get\" action=\"/browse\"\n" ++
    "    hx-get=\"/browse\"\n" ++
    "    hx-trigger=\"" ++ initial_search_trigger() ++
    "\"\n    hx-target=\"#htmx-results\" hx-swap=\"outerHTML show:none\"\n" ++
    "    hx-indicator=\"#htmx-loading\">\n" ++
    "    <label>Search the guide <input name=\"q\" type=\"search\"></label>\n" ++
    "    <span id=\"htmx-loading\" class=\"htmx-indicator\">Searching…</span>\n" ++
    "  </form>\n" ++
    "  <div id=\"htmx-results\"></div>\n" ++
    "</div>\n\n"}</code><code><span class="code-comment">{"<!-- /browse returns this trigger after the last result. -->"}</span>{"\n"}{Example.nodes([more_trigger(url("/browse?{page}"), <></>)], "")}</code></pre>

def react_form_code() -> String:
  "function GuideSearch() {\n" ++
    "  const [draft, setDraft] = useState('')\n" ++
    "  const [q, setQuery] = useState('')\n\n" ++
    "  useEffect(() => {\n" ++
    "    const timer = setTimeout(() => setQuery(draft.trim()), 300)\n" ++
    "    return () => clearTimeout(timer)\n" ++
    "  }, [draft])\n\n" ++
    "  return <>\n" ++
    "    <form onSubmit={event => {\n" ++
    "      event.preventDefault()\n" ++
    "      setQuery(draft.trim())\n" ++
    "    }}>\n" ++
    "      <input type=\"search\" name=\"q\" aria-label=\"Search the guide\"\n" ++
    "        value={draft} onChange={event => setDraft(event.target.value)} />\n" ++
    "    </form>\n" ++
    "    <ChapterPages key={q} q={q} />\n" ++
    "  </>\n" ++
    "}\n\n"

def react_list_code() -> String:
  "  const list = useRef(null)\n" ++
    "  const more = useRef(null)\n" ++
    "  useEffect(() => {\n" ++
    "    if (!loadMore || !more.current) return\n" ++
    "    const observer = new IntersectionObserver(([entry]) => {\n" ++
    "      if (entry.isIntersecting) loadMore()\n" ++
    "    }, { root: list.current })\n" ++
    "    observer.observe(more.current)\n" ++
    "    return () => observer.disconnect()\n" ++
    "  }, [loadMore])\n\n" ++
    "  return <div ref={list} style={{ maxHeight: 272, overflowY: 'auto' }}>\n" ++
    "    {busy && <p role=\"status\">Loading…</p>}\n" ++
    "    {failed && <p role=\"alert\">Couldn’t load chapters.</p>}\n" ++
    "    <ChapterLinks pages={pages} />\n" ++
    "    {loadMore && <div ref={more} style={{ height: 1 }} aria-hidden=\"true\" />}\n" ++
    "  </div>\n" ++
    "}"

def react_example() -> Html.Html:
  <pre tabindex="0" aria-label="React search and pagination" data-search-implementation="react"><code data-language="jsx">{"import { useEffect, useRef, useState } from 'react'\n\n"}{react_form_code()}{
      "function ChapterPages({ q }) {\n" ++
      "  const [page, setPage] = useState(1)\n" ++
      "  const [pages, setPages] = useState([])\n" ++
      "  const [failed, setFailed] = useState(false)\n" ++
      "  const busy = !failed && pages.length < page\n\n" ++
      "  useEffect(() => {\n" ++
      "    const request = new AbortController()\n" ++
      "    const { signal } = request\n" ++
      "    readPage(q, page, signal).then(result => {\n" ++
      "      if (!signal.aborted) setPages(current => [...current, result])\n" ++
      "    }).catch(() => {\n" ++
      "      if (!signal.aborted) setFailed(true)\n" ++
      "    })\n" ++
      "    return () => request.abort()\n" ++
      "  }, [q, page])\n\n" ++
      "  const next = pages.at(-1)?.nextPage\n" ++
      "  const loadMore = next && !busy && !failed ? () => setPage(next) : null\n"}{react_list_code()}</code></pre>

def tanstack_example() -> Html.Html:
  <pre tabindex="0" aria-label="TanStack Query search and pagination" data-search-implementation="tanstack" hidden><code data-language="jsx">{"import { useEffect, useRef, useState } from 'react'\nimport { useInfiniteQuery } from '@tanstack/react-query'\n\n// Mount GuideSearch inside a QueryClientProvider.\n"}{react_form_code()}{
      "function ChapterPages({ q }) {\n" ++
      "  const { data, isFetching: busy, isError: failed,\n" ++
      "    hasNextPage, fetchNextPage } = useInfiniteQuery({\n" ++
      "    queryKey: ['chapters', q],\n" ++
      "    queryFn: ({ pageParam, signal }) => readPage(q, pageParam, signal),\n" ++
      "    initialPageParam: 1,\n" ++
      "    getNextPageParam: page => page.nextPage ?? undefined,\n" ++
      "  })\n" ++
      "  const pages = data?.pages ?? []\n\n" ++
      "  const loadMore = hasNextPage && !busy && !failed\n" ++
      "    ? () => fetchNextPage({ cancelRefetch: false })\n" ++
      "    : null\n"}{react_list_code()}</code></pre>

def comparison() -> Html.Html:
  <div class="example htmx-markup">
    <div class="search-comparison-header">
      <select aria-label="Compare HTMX with">
        <option value="react">React</option>
        <option value="tanstack">React + TanStack Query</option>
      </select>
      <span>HTMX</span>
    </div>
    <div class="search-comparison-surface">
      <div class="search-comparison-left">{react_example()}{tanstack_example()}</div>
      <div class="search-comparison-right">{htmx_example()}</div>
      <div class="search-comparison-divider" role="slider" tabindex="0"
        aria-label="Code comparison divider" aria-valuemin="0" aria-valuemax="100"
        aria-valuenow="38" aria-valuetext="38% React, 62% HTMX">
        <span aria-hidden="true">↔</span>
      </div>
    </div>
  </div>
