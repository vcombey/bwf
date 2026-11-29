import Base
import ../../libs/html/Html.bend as Html
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text
import ./Crypto.bend as Crypto

# A marker carries a digest of the rendered bytes, including escaped content and CSRF.
# A socket can catch up after the HTTP response without resending that response.
def marker_name(outer: Maybe<&2, String>, tag: String, fields: List<&2, Text.Field>) -> String:
  match outer:
    case Some{_}: "outer"
    case None{}:
      name = Text.value_or(Text.lookup(fields, "name"), "")
      Text.choose(String, String.eq(tag, "meta"), name, "")

def marker(tag: String, +fields: List<&2, Text.Field>) -> String:
  marker_name(Text.lookup(fields, "data-bwf-refresh"), tag, fields)

def live(nodes: List<&2, Html.Html>) -> Bool:
  match nodes:
    case Nil{}: False{}
    case Html.Element{tag, fields, children} <> rest:
      String.eq(marker(tag, fields), "outer") || live(children) || live(rest)
    case Html.Void{tag, fields} <> rest:
      +name = marker(tag, fields)
      String.eq(name, "bwf-auto-refresh") || String.eq(name, "bwf-refresh-contents") || live(rest)
    case Html.Fragment{children} <> rest: live(children) || live(rest)
    case _ <> rest: live(rest)

def digest_result(result: Result<&1, &1, U32 & String, String>) -> String:
  match result:
    case Done{s}: s
    case Fail{_}: ""

def digest(text: String) -> IO(String):
  do IO<String>:
    result : Result<&1, &1, U32 & String, String> <- Crypto.hmac("bwf-render-v1", text)
    return digest_result(result)

def stamp(fields: List<&2, Text.Field>, hash: String) -> List<&2, Text.Field>:
  Text.Field{"data-bwf-snapshot", hash} <> fields

def attributes(kind: String, fields: List<&2, Text.Field>, page: String, siblings: List<&2, Html.Html>, node: Html.Html) -> IO(List<&2, Text.Field>):
  match kind:
    case "bwf-auto-refresh": IO.pure(List<&2, Text.Field>, stamp(fields, page))
    case "bwf-refresh-contents":
      do IO<List<&2, Text.Field>>:
        hash : String <- digest(Html.render_all(siblings))
        return stamp(fields, hash)
    case "outer":
      do IO<List<&2, Text.Field>>:
        hash : String <- digest(Html.render(node))
        return stamp(fields, hash)
    case _: IO.pure(List<&2, Text.Field>, fields)

def decorate(nodes: List<&2, Html.Html>, +siblings: List<&2, Html.Html>, +page: String) -> IO(List<&2, Html.Html>):
  match nodes:
    case Nil{}: IO.pure(List<&2, Html.Html>, [])
    case Html.Element{+tag, +fields, +children} <> rest:
      do IO<List<&2, Html.Html>>:
        attrs : List<&2, Text.Field> <- attributes(marker(tag, fields), fields, page, siblings, Html.Element{tag, fields, children})
        inner : List<&2, Html.Html> <- decorate(children, children, page)
        tail : List<&2, Html.Html> <- decorate(rest, siblings, page)
        return Html.Element{tag, attrs, inner} <> tail
    case Html.Void{+tag, +fields} <> rest:
      do IO<List<&2, Html.Html>>:
        attrs : List<&2, Text.Field> <- attributes(marker(tag, fields), fields, page, siblings, Html.Void{tag, fields})
        tail : List<&2, Html.Html> <- decorate(rest, siblings, page)
        return Html.Void{tag, attrs} <> tail
    case Html.Fragment{children} <> rest:
      do IO<List<&2, Html.Html>>:
        inner : List<&2, Html.Html> <- decorate(children, siblings, page)
        tail : List<&2, Html.Html> <- decorate(rest, siblings, page)
        return Html.Fragment{inner} <> tail
    case node <> rest:
      do IO<List<&2, Html.Html>>:
        tail : List<&2, Html.Html> <- decorate(rest, siblings, page)
        return node <> tail

def rendered(enabled: Bool, +prefix: String, +nodes: List<&2, Html.Html>) -> IO(Http.Response):
  match enabled:
    case False{}: IO.pure(Http.Response, Http.html(200, prefix ++ Html.render_all(nodes)))
    case True{}:
      do IO<Http.Response>:
        +hash : String <- digest(prefix ++ Html.render_all(nodes))
        content : List<&2, Html.Html> <- decorate(nodes, nodes, hash)
        return Http.with_header("X-Bwf-Snapshot", hash, Http.html(200, prefix ++ Html.render_all(content)))

def render(prefix: String, +node: Html.Html) -> IO(Http.Response):
  rendered(live([node]), prefix, [node])
