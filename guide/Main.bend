import Base
import ../libs/http/Http.bend as Http
import ../libs/html/Html.bend as Html
import ../src/Bwf/Server.bend as Server
import ../src/Bwf/Controller.bend as Controller
import ../src/Bwf/Router.bend as Router
import ./Guide.openapi.yaml as Api
import ./View.bsx as View

def index(config: Controller.Config) -> IO(Api.IndexResponse):
  do IO<Api.IndexResponse>:
    return Api.Index200{View.index()}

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
    case Api.OnChapter{}: chapter
    case Api.OnSearch{}: search

def app(request: Http.Request) -> IO(Http.Response):
  Router.dispatch(~View.layout, Api.mount(~handler), Controller.Config{"", "/", False{}}, request)

def main() -> IO(Unit):
  Server.serve(~app, "127.0.0.1", 18089)
