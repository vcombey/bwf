import Base
import ../libs/http/Http.bend as Http
import ../src/Bwf/Server.bend as Server
import ../src/Bwf/Controller.bend as Controller
import ../src/Bwf/Router.bend as Router
import ./Guide.openapi.yaml as Api
import ./View.bsx as View

def index(config: Controller.Config) -> IO(Api.IndexResponse):
  IO.pure(Api.IndexResponse, Api.Index200{"Le guide Bwf", View.index()})

def chapter_response(page: Maybe<&2, View.Page>) -> IO(Api.ChapterResponse):
  match page:
    case Some{View.Page{title, body}}: IO.pure(Api.ChapterResponse, Api.Chapter200{title, body})
    case None{}: IO.pure(Api.ChapterResponse, Api.Chapter404{"Chapitre introuvable", View.missing()})

def chapter(config: Controller.Config, slug: Api.ChapterSlugSegment) -> IO(Api.ChapterResponse):
  chapter_response(View.chapter(Api.encode_ChapterSlugSegment(slug)))

def search(config: Controller.Config, query: Api.SearchQuery) -> IO(Api.SearchResponse):
  Api.SearchQuery{term} = query
  IO.pure(Api.SearchResponse, Api.Search200{"Recherche", View.search(term)})

def handler(op: Api.Operation) -> Api.Handler(op):
  match op:
    case Api.OnIndex{}: index
    case Api.OnChapter{}: chapter
    case Api.OnSearch{}: search

def app(request: Http.Request) -> IO(Http.Response):
  Router.dispatch(~View.layout, Api.mount(~handler), Controller.Config{"", "/", False{}}, request)

def main() -> IO(Unit):
  Server.serve(~app, "127.0.0.1", 18089)
