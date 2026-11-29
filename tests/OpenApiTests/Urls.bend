import Base
import ./ViewProbe.bend as V
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../libs/json/Json.bend as Json

def page(+driver: String, +entry: String, source: String) -> IO(String):
  do IO<String>:
    Host.write(entry,source)
    result : U32 & (String & String) <- Probe.command(driver,["test","--entry",entry],"")
    raw : String <- Host.process_result(result)
    value : Json.Json <- Probe.parse(Json.parse(String.trim(raw)))
    Probe.string(Some{value})

def view(+driver: String, +entry: String, +source: String) -> IO(Unit):
  +template : String = "/articles/{id}?{page}&{order}"
  +action : String = "action=\"/articles/mon-article?page=2&amp;order=recent\""
  +none = Probe.replace(source,"Some{Api.UpdateArticlePage{2, Unit{}}}","None{}")
  +reordered = Probe.replace(Probe.replace(source,template,"/articles/{id}?order={sort_order}&{page}"),", order:",", sort_order:")
  +nested = Probe.replace(Probe.replace(source, "def editor(", "def title_field() -> Html.Html:\n  <input name=\"titel\" />\n\ndef editor("),
    "<input name=\"title\" required />", "{title_field()}")
  do IO<Unit>:
    +original : String <- page(driver,entry,source)
    Probe.expect(String.contains(original,action) && String.contains(original,"href=\"/articles/mon-article\""), "Incorrect typed URL")
    V.compile(driver,entry,reordered,V.Output{original})
    V.compile(driver,entry,none,V.Contains{"action=\"/articles/mon-article?order=recent\""})
    V.compile(driver,entry,Probe.replace(none,"Some{Api.Recent{}}","None{}"),V.Contains{"action=\"/articles/mon-article\""})
    V.compile(driver,entry,Probe.replace(source, "method=\"post\" action={url(\"" ++ template ++ "\")}",
      "action={url(\"" ++ template ++ "\")} method=\"POST\""),V.Contains{action})
    V.edits(driver,entry,source,[
      V.Edit{"?{page}&{order}", "?{oops}", V.Error{"Unknown query"}},
      V.Edit{"?{page}&{order}", "?{page}&page={other}", V.Error{"Duplicate query"}},
      V.Edit{"?{page}&{order}", "?{order", V.Error{"Expected {name}"}},
      V.Edit{"/articles/{id}?", "/article/{id}?", V.Error{"Unknown OpenAPI route"}},
      V.Edit{"method=\"post\"", "method=\"get\"", V.Error{"named form controls"}},
      V.Edit{"name=\"title\"", "name=\"titel\"", V.Error{"Unknown form field"}},
      V.Edit{"method=\"post\"", "method=\"post\" enctype=\"multipart/form-data\"", V.Error{"requires application/x-www-form-urlencoded"}},
      V.Edit{"?{page}&{order}", "?page={order}", V.Error{"UpdateArticlePage"}},
      V.Edit{"?{page}&{order}", "?order={missing}", V.Error{"missing"}},
      V.Edit{"UpdateArticlePage{2,", "UpdateArticlePage{0,", V.Error{"Empty"}},
      V.Edit{"ArticleId{\"mon-article\",", "ArticleId{\"new\",", V.Error{"Empty"}}])
    V.compile(driver,entry,nested,V.Error{"Unknown form field"})

def route(path: String, name: String) -> String:
  "  " ++ path ++ ":\n    get: {operationId: " ++ name ++ ", responses: {'200': {description: OK}}}\n"

def crossed() -> String:
  "openapi: 3.1.0\ninfo: {title: Crossing paths, version: '1'}\npaths:\n" ++
  "  /articles/{id}:\n    get:\n      operationId: showArticle\n      parameters: [{in: path, name: id, required: true, schema: {type: integer, format: uint32}}]\n      responses: {'200': {description: OK}}\n" ++
  "  /{section}/new:\n    get:\n      operationId: newArticle\n      parameters: [{in: path, name: section, required: true, schema: {type: string, enum: [articles]}}]\n      responses: {'200': {description: OK}}\n"

def variants(+driver: String, +entry: String, +variant: String, +contract: String, +source: String, +precedence: String) -> IO(Unit):
  +custom = Probe.replace(source,"../../../docs/examples/articles.openapi.yaml","./variant.yaml")
  +params : String = "- name: page\n          in: query\n"
  +free = Probe.replace(Probe.replace(custom,"Api.UpdateArticlePage>","String>"),"Api.UpdateArticlePage{2, Unit{}}","\"a & b/é\"")
  +plain = Probe.replace(contract,"{type: integer, minimum: 1, maximum: 4294967295}","{type: string}")
  do IO<Unit>:
    Host.write(variant,Probe.replace(contract,"application/x-www-form-urlencoded:","application/json:"))
    V.compile(driver,entry,custom,V.Error{"does not accept URL-encoded forms"})
    Host.write(variant,Probe.replace(contract,params,params ++ "          required: true\n"))
    V.compile(driver,entry,Probe.replace(custom,"?{page}&{order}","?{order}"),V.Error{"Missing required query"})
    Host.write(variant,plain)
    V.compile(driver,entry,free,V.Contains{"page=a%20%26%20b%2F%C3%A9"})
    Host.write(variant,Probe.replace(plain,"paths:\n","paths:\n" ++ route("/articles/fixed","fixed")))
    V.compile(driver,entry,free,V.Error{"Overlapping OpenAPI routes"})
    Host.write(variant,Probe.replace(plain,"paths:\n","paths:\n" ++ route("/articles/new","newArticle")))
    V.compile(driver,entry,precedence,V.Output{"/articles/new"})
    # Only the first method accepts the literal "new" as its id.
    +both : String = Probe.replace(plain,"  /articles/{id}:\n","  /articles/{id}:\n    delete:\n      operationId: deleteAnyArticle\n      parameters: [{in: path, name: id, required: true, schema: {type: string}}]\n      responses: {'204': {description: Done}}\n")
    Host.write(variant,Probe.replace(both,"components:\n",route("/articles/new","fixedArticle") ++ "components:\n"))
    V.compile(driver,entry,free,V.Error{"Overlapping OpenAPI routes"})
    Host.write(variant,crossed())
    V.compile(driver,entry,Probe.replace(precedence,"~Unit, ~Api.route_newArticle()","~Api.NewArticlePath, ~Api.route_newArticle()"),V.Output{"/:section/new"})

def check(+root: String, +tmp: String) -> IO(Unit):
  +driver = root ++ "/scripts/bwf"
  +entry = tmp ++ "/View.bsx"
  do IO<Unit>:
    original : String <- Host.read(root ++ "/examples/openapi/Article.bsx")
    +source : String = Probe.replace(original,"import ../../","import ../../../")
    view(driver,entry,source)
    contract : String <- Host.read(root ++ "/docs/examples/articles.openapi.yaml")
    precedence : String <- Host.read(root ++ "/tests/OpenApiTests/precedence.fixture.bend")
    variants(driver,entry,tmp ++ "/variant.yaml",contract,source,precedence)
    +wire : String <- Host.read(root ++ "/tests/OpenApiTests/wire.fixture.bend")
    V.compile(driver,entry,wire,V.Output{"/articles/mon-article?page=2&order=recent A B"})
    V.edits(driver,entry,wire,[
      V.Edit{"order=recent","order=recent&order=oldest",V.Contains{"Duplicate scalar"}},
      V.Edit{"page=2","page=0",V.Contains{"Invalid UpdateArticlePage"}},
      V.Edit{"title=A+B","titel=X",V.Contains{"Unknown form field"}}])
    IO.print("PASS OpenAPI BSX URL rendering, schema diagnostics and request round trip")
