import Base
import bend-web-framework@0.1.0.0/Http.bend as Http
import bend-web-framework@0.1.0.0/Controller.bend as Controller
import bend-web-framework@0.1.0.0/Router.bend as Router
import ./variant.yaml as Api

def first(found: List<&1, Router.Candidate>) -> String:
  match found:
    case Router.Candidate{_, pattern, _} <> _: pattern
    case Nil{}: ""

def endpoints() -> List<&1, Router.Endpoint>:
  [Router.handled_by(~Api.ShowArticlePath, ~Api.route_showArticle(), ~(cfg => args => do IO<Controller.Response>: return Controller.text(200, "show"))),
   Router.handled_by(~Unit, ~Api.route_newArticle(), ~(cfg => args => do IO<Controller.Response>: return Controller.text(200, "new")))]

def chosen(request: Http.Request) -> String:
  first(Router.candidates(endpoints(), Controller.Config{"", "", False{}}, request, String.split("/articles/new", '/')))

def result(parsed: Result<&2, &2, String, Http.Request>) -> String:
  match parsed:
    case Done{request}: chosen(request)
    case Fail{message}: message

def main() -> String:
  result(Http.parse("GET /articles/new HTTP/1.1\r\n\r\n"))
