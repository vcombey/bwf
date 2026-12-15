import Base
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/StaticSite.bend as StaticSite
import ./Book.bend as Book
import ./Catalog.bend as Catalog
import ./Guide.openapi.yaml as Api
import ./Landing.bend as Landing
import ./Main.bend as Server
import ./View.bend as View

def chapter_paths(+french: Bool, chapters: List<&2, Book.Chapter>) -> List<&2, String>:
  match chapters:
    case Nil{}: []
    case Book.Chapter{slug, _, _, _} <> rest:
      View.localized(french, url("/chapitres/{slug}")) <> chapter_paths(french, rest)

def paths() -> List<&2, String>:
  List.append(&2, String, ["/", "/code", "/guide", "/fr/guide", "/recherche", "/fr/recherche", "/openapi-preview"],
    List.append(&2, String, chapter_paths(False{}, View.all_chapters(Catalog.parts(False{}))),
      chapter_paths(True{}, View.all_chapters(Catalog.parts(True{})))))

def page(view: Html.Html) -> IO(Http.Response):
  do IO<Http.Response>:
    return Http.html(200, Html.render_document(view))

def render_path(path: String, request: Http.Request) -> IO(Http.Response):
  match path:
    case "/": page(Landing.static_page())
    case "/recherche": page(View.static_search(False{}))
    case "/fr/recherche": page(View.static_search(True{}))
    case _: Server.app(request)

def render(request: Http.Request) -> IO(Http.Response):
  Http.Request{method, +path, query, headers, body} = request
  render_path(path, Http.Request{method, path, query, headers, body})

def main() -> IO(Unit):
  StaticSite.export(~render, paths())
