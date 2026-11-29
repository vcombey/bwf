import Base
import ../../libs/html/Html.bend as Html
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ./Crypto.bend as Crypto
import ./RefreshScope.bend as Scope

def digest_result(result: Result<&1, &1, U32 & String, String>) -> String:
  match result:
    case Done{s}: s
    case Fail{_}: ""

def digest(text: String) -> IO(String):
  do IO<String>:
    result : Result<&1, &1, U32 & String, String> <- Crypto.hmac("bwf-render-v1", text)
    return digest_result(result)

def page_body(nodes: List<&2, Html.Html>, +marker: Html.Html) -> List<&2, Html.Html>:
  match nodes:
    case Nil{}: [marker]
    case Html.Element{"body", attributes, children} <> rest:
      Html.Element{"body", attributes, marker <> children} <> rest
    case node <> rest: node <> page_body(rest, marker)

def page(nodes: List<&2, Html.Html>, +marker: Html.Html) -> List<&2, Html.Html>:
  match nodes:
    case Nil{}: [marker]
    case Html.Element{"html", attributes, children} <> rest:
      Html.Element{"html", attributes, page_body(Html.flatten(children), marker)} <> rest
    case node <> rest: node <> page(rest, marker)

def fragment_root(id: Maybe<&2, String>, tag: String, attrs: List<&2, Text.Field>, children: List<&2, Html.Html>, fields: List<&2, Text.Field>) -> List<&2, Html.Html>:
  match id:
    case Some{_}: [Html.Element{tag, Text.Field{"data-bwf-refresh", "outer"} <> List.append(&2, Text.Field, fields, attrs), children}]
    case None{}: [Html.Void{"meta", Text.Field{"name", "bwf-refresh-contents"} <> fields}, Html.Element{tag, attrs, children}]

def fragment_mark(nodes: List<&2, Html.Html>, fields: List<&2, Text.Field>) -> List<&2, Html.Html>:
  match nodes:
    case [Html.Element{tag, +attrs, children}]: fragment_root(Text.lookup(attrs, "id"), tag, attrs, children, fields)
    case content: Html.Void{"meta", Text.Field{"name", "bwf-refresh-contents"} <> fields} <> content

def mark(fragment: Bool, nodes: List<&2, Html.Html>, fields: List<&2, Text.Field>) -> List<&2, Html.Html>:
  match fragment:
    case False{}: page(nodes, Html.Void{"meta", Text.Field{"name", "bwf-auto-refresh"} <> fields})
    case True{}: fragment_mark(nodes, fields)

def rendered(token: String, fragment: Bool, +nodes: List<&2, Html.Html>) -> IO(Http.Response):
  match token:
    case "":
      do IO<Http.Response>:
        return Http.html(200, Html.render_all(nodes))
    case id:
      do IO<Http.Response>:
        +hash : String <- digest(Html.render_all(nodes))
        content : List<&2, Html.Html> = mark(fragment, nodes, [Text.Field{"data-bwf-subscription", id}, Text.Field{"data-bwf-snapshot", hash}])
        return Http.with_header("Cache-Control", "private, no-store", Http.with_header("X-Bwf-Snapshot", hash, Http.html(200, Html.render_all(content))))

def render(eligible: Bool, fragment: Bool, node: Html.Html) -> IO(Http.Response):
  match eligible:
    case False{}: rendered("", fragment, Html.flatten([node]))
    case True{}:
      do IO<Http.Response>:
        token : String <- Scope.subscription_id()
        rendered(token, fragment, Html.flatten([node]))
