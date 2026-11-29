import Base
import ../libs/http/Http.bend as Http
import ../libs/html/Html.bend as Html
import ../src/Bwf/Server.bend as Server
import ../src/Bwf/Controller.bend as Controller
import ../src/Bwf/Router.bend as Router
import ./Guide.openapi.yaml as Api
import ./View.bsx as View
import ./HtmxDemo.bsx as HtmxDemo
import ./Landing.bsx as Landing
import ./OpenApiDemo.bsx as OpenApiDemo

def index(config: Controller.Config) -> IO(Api.IndexResponse):
  do IO<Api.IndexResponse>:
    return Api.Index200{Landing.page(HtmxDemo.search(Api.BrowseQuery{None{}, None{}}))}

def browse(config: Controller.Config, fragment: Bool, query: Api.BrowseQuery) -> IO(Api.BrowseResponse):
  match fragment:
    case True{}:
      do IO<Api.BrowseResponse>:
        return Api.Browse200Fragment{HtmxDemo.fragment(HtmxDemo.search(query))}
    case False{}:
      do IO<Api.BrowseResponse>:
        return Api.Browse200{Landing.page(HtmxDemo.search(query))}

def guide(config: Controller.Config) -> IO(Api.GuideResponse):
  do IO<Api.GuideResponse>:
    return Api.Guide200{View.index()}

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
        return Api.Chapter404{View.missing()}

def chapter(config: Controller.Config, slug: Api.ChapterSlugSegment) -> IO(Api.ChapterResponse):
  chapter_response(View.chapter(Api.encode_ChapterSlugSegment(slug)))

def search(config: Controller.Config, query: Api.SearchQuery) -> IO(Api.SearchResponse):
  Api.SearchQuery{term} = query
  do IO<Api.SearchResponse>:
    return Api.Search200{View.search(term)}

def handler(op: Api.Operation) -> Api.Handler(op):
  match op:
    case Api.OnIndex{}: index
    case Api.OnBrowse{}: browse
    case Api.OnGuide{}: guide
    case Api.OnOpenapiPreview{}: openapi_preview
    case Api.OnChapter{}: chapter
    case Api.OnSearch{}: search

def app(request: Http.Request) -> IO(Http.Response):
  Router.dispatch(~View.layout, Api.mount(~handler), Controller.Config{"", "/", False{}}, request)

def main() -> IO(Unit):
  Server.serve(~app, "127.0.0.1", 18089)
