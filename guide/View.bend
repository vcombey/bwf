import Base
import bend-web-framework@0.1.1.0/Text.bend as Text
import bend-web-framework@0.1.1.0/Html.bend as Html
import bend-web-framework@0.1.1.0/Static.bend as Static
import bend-web-framework@0.1.1.0/Htmx.bend as Htmx
import ./Guide.openapi.yaml as Api
import ./Book.bend as Book
import ./Catalog.bend as Catalog

def localized(french: Bool, path: String) -> String:
  Catalog.label(french, "", "/fr") ++ path

def layout(+french: Bool, path: String, +query: String, title: String, body: Html.Html) -> Html.Html:
  +lang = Catalog.label(french, "en", "fr")
  +alternate_lang = Catalog.label(french, "fr", "en")
  +alternate_label = Catalog.label(french, "Français", "English")
  +search_label = Catalog.label(french, "Search the guide", "Rechercher dans le guide")
  <html lang={lang} hx-boost="true">
    <head>
      <meta charset="utf-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1" />
      <link rel="icon" href={Static.asset_path("singularity/mark.png")} />
      <title>{title ++ " · Bwf"}</title>
      <link rel="preload" as="style" href={Static.asset_path("singularity/landing.css")} />
      <link rel="stylesheet" href={Static.asset_path("guide.css")} />
      {@Htmx.assets()}
      {@Html.script_module(Static.asset_path("guide.mjs"))}
    </head>
    <body hx-history="false">
      <a class="skip" href="#contenu">{Catalog.label(french, "Skip to content", "Aller au contenu")}</a>
      <header class="mast"><div class="bar">
        <a class="brand" href="/">Bwf<span>/ Guide</span></a>
        <a class="guide-language" href={Catalog.label(french, "/fr", "") ++ path}
          hreflang={alternate_lang} lang={alternate_lang}>{alternate_label}</a>
        <form role="search" method="get" action={localized(french, "/recherche")}>
          <input type="search" name="q" value={query} aria-label={search_label} placeholder={search_label} />
          <button type="submit">{Catalog.label(french, "Search", "Chercher")}</button>
        </form>
      </div></header>
      {body}
    </body>
  </html>

def chapter_link(french: Bool, ch: Book.Chapter) -> Html.Html:
  Book.Chapter{slug, title, _, _} = ch
  <a href={localized(french, url("/chapitres/{slug}"))}>{title}</a>

def nav_links(chapters: List<&2, Book.Chapter>, +active: String, +french: Bool) -> Html.Html:
  match chapters:
    case Nil{}: <></>
    case Book.Chapter{+slug, title, _, _} <> rest:
      current = Text.choose(String, String.eq(Api.encode_ChapterSlugSegment(slug), active), "page", "false")
      <><li><a aria-current={current} href={localized(french, url("/chapitres/{slug}"))}>{title}</a></li>{nav_links(rest, active, french)}</>

def groups(parts: List<&2, Book.Part>, +active: String, +french: Bool) -> Html.Html:
  match parts:
    case Nil{}: <></>
    case Book.Part{_, title, chapters} <> rest:
      <><div class="nav-group"><h3>{title}</h3><ul>{nav_links(chapters, active, french)}</ul></div>{groups(rest, active, french)}</>

def frame(+french: Bool, active: String, content: Html.Html, aside: Html.Html) -> Html.Html:
  <div class="spread">
    <nav class="library" aria-label={Catalog.label(french, "Guide chapters", "Chapitres du guide")}
      hx-target="#guide-page" hx-select="#guide-page > *"
      hx-swap="innerHTML show:#contenu:top" hx-sync="#guide-page:replace">
      <details open><summary>{Catalog.label(french, "Guide chapters", "Sommaire du guide")}</summary>
        <a class="overview" href={localized(french, "/guide")}>{Catalog.label(french, "Guide home", "Accueil du guide")}</a>
        {groups(Catalog.parts(french), active, french)}
      </details>
    </nav>
    <div id="guide-page">
      <main id="contenu">{content}</main>
      <aside class="outline">{aside}</aside>
    </div>
  </div>

def entry_item(french: Bool, ch: Book.Chapter) -> Html.Html:
  Book.Chapter{slug, title, intro, _} = ch
  <li><a href={localized(french, url("/chapitres/{slug}"))}>{title}</a><p>{intro}</p></li>

def entries(chapters: List<&2, Book.Chapter>, +french: Bool) -> Html.Html:
  match chapters:
    case Nil{}: <></>
    case ch <> rest: <>{entry_item(french, ch)}{entries(rest, french)}</>

def stages(parts: List<&2, Book.Part>, +french: Bool) -> Html.Html:
  match parts:
    case Nil{}: <></>
    case Book.Part{id, title, chapters} <> rest:
      <><section class="stage" id={id}><h2>{title}</h2><ul>{entries(chapters, french)}</ul></section>{stages(rest, french)}</>

def stage_links(parts: List<&2, Book.Part>) -> Html.Html:
  match parts:
    case Nil{}: <></>
    case Book.Part{id, title, _} <> rest:
      <><li><a href={"#" ++ id}>{title}</a></li>{stage_links(rest)}</>

def index(+french: Bool) -> Html.Html:
  +title = Catalog.label(french, "BWF Guide", "Guide BWF")
  +part_list = Catalog.parts(french)
  content = {<><h1>{title}</h1>
    <p class="lede">{Catalog.label(french,
      "BWF is a full-stack web framework for Bend. Follow the learning path below to build your first app, then jump into any feature guide for design details and reference.",
      "BWF est un framework web full-stack pour Bend. Suivez le parcours ci-dessous pour construire votre premier projet, puis consultez chaque guide thématique pour les détails techniques.")}</p>
    <div class="guide-actions">
      <a class="start" href={localized(french, "/chapitres/installation")}>{Catalog.label(french, "Installing BWF", "Installer BWF")}</a>
      <a class="start-secondary" href={localized(french, "/chapitres/journal")}>{Catalog.label(french, "Your First Project", "Votre premier projet")}</a>
    </div>
    <div class="stages">{stages(part_list, french)}</div></> : Html.Html}
  +toc = Catalog.label(french, "Learning Path", "Parcours")
  layout(french, "/guide", "", title, frame(french, "", content,
    <nav aria-label={toc}><h2>{toc}</h2><ul>{stage_links(part_list)}</ul></nav>))

def sections(items: List<&2, Book.Section>) -> Html.Html:
  match items:
    case Nil{}: <></>
    case Book.Section{id, title, body} <> rest:
      <><section id={id}><h2>{title}</h2>{@body}</section>{sections(rest)}</>

def outline(items: List<&2, Book.Section>) -> Html.Html:
  match items:
    case Nil{}: <></>
    case Book.Section{id, title, _} <> rest:
      <><li><a href={"#" ++ id}>{title}</a></li>{outline(rest)}</>

def neighbor(french: Bool, label: String, item: Maybe<&2, Book.Chapter>) -> Html.Html:
  match item:
    case None{}: <></>
    case Some{ch}: <div><small>{label}</small>{chapter_link(french, ch)}</div>

def first(chapters: List<&2, Book.Chapter>) -> Maybe<&2, Book.Chapter>:
  match chapters:
    case ch <> _: Some{ch}
    case Nil{}: None{}

def all_chapters(parts: List<&2, Book.Part>) -> List<&2, Book.Chapter>:
  match parts:
    case Nil{}: []
    case Book.Part{_, _, chapters} <> rest: List.append(&2, Book.Chapter, chapters, all_chapters(rest))

def read_chapter(+french: Bool, ch: Book.Chapter, prev: Maybe<&2, Book.Chapter>, next: Maybe<&2, Book.Chapter>) -> Html.Html:
  Book.Chapter{+slug, +title, intro, +items} = ch
  content = {<><a class="context" href={localized(french, "/guide")}>Bwf Guide</a><h1>{title}</h1><p class="lede">{intro}</p>
    {sections(items)}
    <nav class="pager" aria-label={Catalog.label(french, "Chapter navigation", "Suite du parcours")}>
      {neighbor(french, Catalog.label(french, "Previous", "Précédent"), prev)}
      {neighbor(french, Catalog.label(french, "Next", "Suivant"), next)}
    </nav></> : Html.Html}
  +toc = Catalog.label(french, "On this page", "Dans ce chapitre")
  layout(french, url("/chapitres/{slug}"), "", title,
    frame(french, Api.encode_ChapterSlugSegment(slug), content,
      <nav aria-label={toc}><h2>{toc}</h2><ul>{outline(items)}</ul></nav>))

type Position is Data:
  Position{current: Book.Chapter, previous: Maybe<&2, Book.Chapter>, next: Maybe<&2, Book.Chapter>}

def find_chapter(chapters: List<&2, Book.Chapter>, +slug: String, prev: Maybe<&2, Book.Chapter>) -> Maybe<&2, Position>:
  match chapters:
    case Nil{}: None{}
    case +ch <> +rest:
      Book.Chapter{id, _, _, _} = ch
      Text.choose(Maybe<&2, Position>, String.eq(Api.encode_ChapterSlugSegment(id), slug), Some{Position{ch, prev, first(rest)}}, find_chapter(rest, slug, Some{ch}))

def at_position(french: Bool, position: Maybe<&2, Position>) -> Maybe<&2, Html.Html>:
  match position:
    case None{}: None{}
    case Some{Position{ch, prev, next}}: Some{read_chapter(french, ch, prev, next)}

def canonical_slug(slug: String) -> String:
  match slug:
    case "premiere-page": "installation"
    case "philosophie": "architecture"
    case "fragments-actifs": "auto-refresh"
    case "flux-social": "relations-sql"
    case other: other

def chapter(+french: Bool, slug: String) -> Maybe<&2, Html.Html>:
  at_position(french, find_chapter(all_chapters(Catalog.parts(french)), canonical_slug(slug), None{}))

def missing(+french: Bool) -> Html.Html:
  +title = Catalog.label(french, "Chapter not found", "Chapitre introuvable")
  layout(french, "/guide", "", title, frame(french, "", <><h1>{title}</h1>
    <p><a href={localized(french, "/guide")}>{Catalog.label(french, "Browse the guide", "Retrouver le guide")}</a></p></>, <></>))

def words(nodes: List<&2, Html.Html>) -> String:
  match nodes:
    case Nil{}: ""
    case Html.Trusted{value} <> rest: value ++ words(rest)
    case Html.BwfTextNode{value} <> rest: value ++ words(rest)
    case Html.Element{_, _, children} <> rest: words(children) ++ " " ++ words(rest)
    case Html.Fragment{children} <> rest: words(children) ++ words(rest)
    case _ <> rest: words(rest)

def section_match(+term: String, items: List<&2, Book.Section>) -> Maybe<&2, String>:
  match items:
    case Nil{}: None{}
    case Book.Section{id, heading, body} <> rest:
      matches = String.contains(String.to_lower(heading ++ " " ++ words([body])), term)
      Text.choose(Maybe<&2, String>, matches, Some{id}, section_match(term, rest))

def result_link(french: Bool, ch: Book.Chapter, anchor: String) -> Html.Html:
  Book.Chapter{slug, title, intro, _} = ch
  <li><a href={localized(french, url("/chapitres/{slug}")) ++ anchor}>{title}</a><p>{intro}</p></li>

def add_result(french: Bool, title_match: Bool, section: Maybe<&2, String>, ch: Book.Chapter, rest: List<&2, Html.Html>) -> List<&2, Html.Html>:
  match title_match section:
    case True{} _: result_link(french, ch, "") <> rest
    case False{} Some{id}: result_link(french, ch, "#" ++ id) <> rest
    case False{} None{}: rest

def results(+french: Bool, +term: String, chapters: List<&2, Book.Chapter>) -> List<&2, Html.Html>:
  match chapters:
    case Nil{}: []
    case +ch <> rest:
      Book.Chapter{slug, title, intro, items} = ch
      matches = String.contains(String.to_lower(Api.encode_ChapterSlugSegment(slug) ++ " " ++ title ++ " " ++ intro), term)
      add_result(french, matches, section_match(term, items), ch, results(french, term, rest))

def found(french: Bool, items: List<&2, Html.Html>) -> Html.Html:
  match items:
    case Nil{}: <p>{Catalog.label(french, "No chapters found. Try HTML, session, or HTMX.", "Aucun chapitre trouvé. Essayez « HTML », « session » ou « HTMX ».")}</p>
    case item <> rest: <ul class="results">{@Html.Fragment{item <> rest}}</ul>

def search_page(+french: Bool, +title: String, empty: Bool, +term: String) -> Html.Html:
  match empty:
    case True{}: <><h1>{title}</h1><p>{Catalog.label(french,
      "Enter a topic, function name, or command.", "Saisissez un sujet, un nom de fonction ou une commande.")}</p></>
    case False{}:
      <><h1>{title}</h1><p class="lede">{Catalog.label(french, "Results for “", "Résultats pour « ") ++ term ++ Catalog.label(french, "”", " »")}</p>
        {found(french, results(french, String.to_lower(term), all_chapters(Catalog.parts(french))))}</>

def search(+french: Bool, query: Maybe<&2, String>) -> Html.Html:
  +term = String.trim(Text.value_or(query, ""))
  +title = Catalog.label(french, "Search", "Recherche")
  +path = Text.choose(String, String.is_empty(term), "/recherche", "/recherche?q=" ++ Text.encode(term))
  layout(french, path, term, title, frame(french, "", search_page(french, title, String.is_empty(term), term), <></>))

def section_text(items: List<&2, Book.Section>) -> String:
  match items:
    case Nil{}: ""
    case Book.Section{_, heading, body} <> rest:
      " " ++ heading ++ " " ++ words([body]) ++ section_text(rest)

def static_results(+french: Bool, chapters: List<&2, Book.Chapter>) -> List<&2, Html.Html>:
  match chapters:
    case Nil{}: []
    case Book.Chapter{+slug, +title, +intro, sections} <> rest:
      text = Api.encode_ChapterSlugSegment(slug) ++ " " ++ title ++ " " ++ intro ++ section_text(sections)
      <li data-search-text={text}><a href={localized(french, url("/chapitres/{slug}"))}>{title}</a><p>{intro}</p></li> <> static_results(french, rest)

def static_search(+french: Bool) -> Html.Html:
  +title = Catalog.label(french, "Search", "Recherche")
  content = {<section data-static-search>
    <h1>{title}</h1>
    <ul class="results">{@Html.Fragment{static_results(french, all_chapters(Catalog.parts(french)))}}</ul>
    <p data-search-empty hidden>{Catalog.label(french, "No chapters found.", "Aucun chapitre trouvé.")}</p>
  </section> : Html.Html}
  layout(french, "/recherche", "", title, frame(french, "", content, <></>))
