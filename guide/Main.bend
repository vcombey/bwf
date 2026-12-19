import Base
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Server.bend as Server
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Router.bend as Router
import bend-web-framework@0.1.2.0/ErrorPage.bend as ErrorPage
import bend-web-framework@0.1.2.0/Text.bend as Text
import ./Guide.openapi.yaml as Api
import ./View.bend as View
import ./HtmxDemo.bend as HtmxDemo
import ./Landing.bend as Landing
import ./Explorer.bend as Explorer
import ./OpenApiDemo.bend as OpenApiDemo

def index(config: Controller.Config) -> IO(Api.IndexResponse):
  do IO<Api.IndexResponse>:
    return Api.Index200{Landing.page(HtmxDemo.search(Api.BrowseQuery{None{}, None{}}))}

def browse(config: Controller.Config, query: Api.BrowseQuery) -> IO(Api.BrowseResponse):
  do IO<Api.BrowseResponse>:
    return Api.Browse200{HtmxDemo.demo(HtmxDemo.search(query))}

def guide(config: Controller.Config) -> IO(Api.GuideResponse):
  do IO<Api.GuideResponse>:
    return Api.Guide200{View.index(False{})}

def guide_fr(config: Controller.Config) -> IO(Api.GuideFrResponse):
  do IO<Api.GuideFrResponse>:
    return Api.GuideFr200{View.index(True{})}

def explorer(config: Controller.Config) -> IO(Api.ExplorerResponse):
  do IO<Api.ExplorerResponse>:
    return Api.Explorer200{Explorer.page()}

def openapi_preview(config: Controller.Config) -> IO(Api.OpenapiPreviewResponse):
  do IO<Api.OpenapiPreviewResponse>:
    return Api.OpenapiPreview200{OpenApiDemo.swagger()}

def chapter_response(page: Maybe<&2, Html.Html>) -> IO(Api.ChapterResponse):
  match page:
    case Some{view}:
      do IO<Api.ChapterResponse>:
        return Api.Chapter200{view}
    case None{}:
      do IO<Api.ChapterResponse>:
        return Api.Chapter404{View.missing(False{})}

def chapter(config: Controller.Config, slug: Api.ChapterSlugSegment) -> IO(Api.ChapterResponse):
  chapter_response(View.chapter(False{}, Api.encode_ChapterSlugSegment(slug)))

def chapter_fr_response(page: Maybe<&2, Html.Html>) -> IO(Api.ChapterFrResponse):
  match page:
    case Some{page}:
      do IO<Api.ChapterFrResponse>:
        return Api.ChapterFr200{page}
    case None{}:
      do IO<Api.ChapterFrResponse>:
        return Api.ChapterFr404{View.missing(True{})}

def chapter_fr(config: Controller.Config, slug: Api.ChapterFrSlugSegment) -> IO(Api.ChapterFrResponse):
  chapter_fr_response(View.chapter(True{}, Api.encode_ChapterFrSlugSegment(slug)))

def default_layout(body: Html.Html) -> Html.Html:
  View.layout(False{}, "/guide", "", "Bwf", body)

def search(config: Controller.Config, query: Api.SearchQuery) -> IO(Api.SearchResponse):
  Api.SearchQuery{term} = query
  do IO<Api.SearchResponse>:
    return Api.Search200{View.search(False{}, term)}

def search_fr(config: Controller.Config, query: Api.SearchFrQuery) -> IO(Api.SearchFrResponse):
  Api.SearchFrQuery{term} = query
  do IO<Api.SearchFrResponse>:
    return Api.SearchFr200{View.search(True{}, term)}

def handler(op: Api.Operation) -> Api.Handler(op):
  match op:
    case Api.OnIndex{}: index
    case Api.OnBrowse{}: browse
    case Api.OnGuide{}: guide
    case Api.OnExplorer{}: explorer
    case Api.OnOpenapiPreview{}: openapi_preview
    case Api.OnChapter{}: chapter
    case Api.OnSearch{}: search
    case Api.OnGuideFr{}: guide_fr
    case Api.OnChapterFr{}: chapter_fr
    case Api.OnSearchFr{}: search_fr

def app(wire: Http.Request) -> IO(Http.Response):
  +request = wire
  layout = Text.choose(Html.Html -> Html.Html, String.eq(Http.request_path(request), url("/browse")), Landing.document, default_layout)
  Router.dispatch_with_layout(layout, ErrorPage.defaults(), Api.mount(~handler), Controller.Config{"", "/", False{}}, request)

def main() -> IO(Unit):
  Server.serve(~app, "127.0.0.1", 18089)
