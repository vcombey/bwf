import Base
import ./api.json as Api
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Http.bend as Http
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Contract.bend as Contract

def render_query(q: Api.FindQuery) -> String:
  Api.FindQuery{tags, ids} = q
  url("/find?tag={tags}&id={ids}")

def query(fields: List<&2, Text.Field>) -> Result<&2, &2, String, String>:
  do Result<&2, &2, String, String>:
    q : Api.FindQuery <- Api.decode_FindQuery(fields)
    return render_query(q)

def get_revision(h: Api.FindRequestHeaders) -> U32:
  Api.FindRequestHeaders{n} = h
  n

def revision(raw: String) -> Result<&2, &2, String, U32>:
  do Result<&2, &2, String, U32>:
    r : Http.Request <- Http.parse(raw)
    h : Api.FindRequestHeaders <- Api.decode_FindRequestHeaders(Http.request_headers(r))
    return get_revision(h)

def print_headers(row: Controller.Response) -> IO(Unit):
  IO.print(Http.render(Controller.finish(~(body => body), row), False{}))

def checked(link: Result<&2, &2, String, Api.Find200HeadersLinkValue>) -> IO(Unit):
  match link:
    case Fail{err}: IO.print(err)
    case Done{x}:
      do IO<Unit>:
        row : Controller.Response <- Api.render_FindResponse(Api.Find200{Api.Find200Headers{x, Some{3}}})
        print_headers(row)

def media_body(raw: String) -> Result<&2, &2, String, String>:
  do Result<&2, &2, String, String>:
    r : Http.Request <- Http.parse(raw)
    Contract.read_body_as(~String, ~Api.read_json_IssueInput, "application/vnd.bwf.issue+json", r)

def class_reply(s: Result<&2, &2, String, Api.Find2XXStatus>) -> IO(Unit):
  match s:
    case Fail{_}: IO.print("no class")
    case Done{code}:
      do IO<Unit>:
        r : Controller.Response <- Api.render_FindResponse(Api.Find2XX{code})
        print_headers(r)

def default_reply(s: Result<&2, &2, String, Api.FindDefaultStatus>) -> IO(Unit):
  match s:
    case Fail{_}: IO.print("no default")
    case Done{code}:
      do IO<Unit>:
        r : Controller.Response <- Api.render_FindResponse(Api.FindDefault{code})
        print_headers(r)

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print(Result.default(&2, &2, String, String, query([Text.Field{"id","4"}, Text.Field{"tag","a /"}, Text.Field{"id","2"}, Text.Field{"tag",""}]), "!"))
    IO.print(Result.default(&2, &2, String, String, query([Text.Field{"id","4"}]), "!"))
    IO.print(Result.default(&2, &2, String, String, query([]), "!"))
    IO.print(Result.default(&2, &2, String, String, query([Text.Field{"id","invalid"}]), "!"))
    IO.print(U32.show(Result.default(&2, &2, String, U32, revision("GET /find HTTP/1.1\r\nx-ReViSiOn: 9\r\n\r\n"), 0)))
    IO.print(Result.default(&2, &2, String, String, media_body("POST /issue HTTP/1.1\r\nContent-Type: application/vnd.bwf.issue+json; charset=utf-8\r\n\r\n\"yes\""), "!"))
    IO.print(Result.default(&2, &2, String, String, media_body("POST /issue HTTP/1.1\r\nContent-Type: application/json\r\n\r\n\"wrong\""), "!"))
    issue : Controller.Response <- Api.render_IssueResponse(Api.Issue200{"yes"})
    print_headers(issue)
    class_reply(Api.make_Find2XXStatus(201))
    class_reply(Api.make_Find2XXStatus(200))
    default_reply(Api.make_FindDefaultStatus(404))
    default_reply(Api.make_FindDefaultStatus(202))
    default_reply(Api.make_FindDefaultStatus(999))
    checked(Api.make_Find200HeadersLinkValue("next"))
    checked(Api.make_Find200HeadersLinkValue("bad\nvalue"))
