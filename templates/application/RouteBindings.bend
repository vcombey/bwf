import Base
import Bwf.Controller as Controller
import Bwf.Http as Http
import Bwf.Router as Router
import ./openapi.yaml as Api
import ./Controller/Home.bend as Home
import ./View/Home.bsx as View

def handler(operation: Api.Operation) -> Api.Handler(operation):
  match operation:
    case Api.OnHome{}: Home.action

def app(request: Http.Request) -> IO(Http.Response):
  Router.dispatch(~View.layout, Api.mount(~handler), Controller.Config{"", "/", False{}}, request)
