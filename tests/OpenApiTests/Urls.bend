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
      V.Edit{"<input name=\"title\" required />", "<input />", V.Error{"Missing required form field"}},
      V.Edit{"<input name=\"title\" required />", "<input name=\"title\" disabled />", V.Error{"Missing required form field"}},
      V.Edit{"<input name=\"title\" required />", "<fieldset disabled><input name=\"title\" /></fieldset>", V.Error{"Missing required form field"}},
      V.Edit{"<input name=\"title\" required />", "<input name=\"title\" /><input name=\"title\" />", V.Error{"Duplicate scalar"}},
      V.Edit{"<input name=\"title\" required />", "<select name=\"title\" multiple></select>", V.Error{"require an array"}},
      V.Edit{"<input name=\"title\" required />", "<input name=\"title\" maxlength=\"24\" />", V.Error{"disagrees"}},
      V.Edit{"<input name=\"title\" required />", "<input type=\"file\" name=\"title\" />", V.Error{"multipart"}},
      V.Edit{"<input name=\"title\" required />", "<input name=\"title\" name=\"other\" />", V.Error{"Duplicate attribute"}},
      V.Edit{"<button type=\"submit\">", "<button type=\"submit\" hx-post=\"/other\">", V.Error{"destination"}},
      V.Edit{"<input name=\"title\" required />", "<fieldset disabled><legend><input name=\"title\" /></legend></fieldset>", V.Contains{"<legend>"}},
      V.Edit{"method=\"post\"", "method=\"post\" enctype=\"multipart/form-data\"", V.Error{"requires application/x-www-form-urlencoded"}},
      V.Edit{"?{page}&{order}", "?page={order}", V.Error{"UpdateArticlePage"}},
      V.Edit{"?{page}&{order}", "?order={missing}", V.Error{"missing"}},
      V.Edit{"UpdateArticlePage{2,", "UpdateArticlePage{0,", V.Error{"Empty"}},
      V.Edit{"ArticleId{\"mon-article\",", "ArticleId{\"new\",", V.Error{"Empty"}}])
    V.compile(driver,entry,nested,V.Error{"Unknown form field"})
    V.compile(driver,entry,Probe.replace(Probe.replace(nested,"  <>","  field = title_field()\n  <>"),"{title_field()}","{field}"),V.Error{"Unknown form field"})
    V.compile(driver,entry,Probe.replace(Probe.replace(source,"action={url(\"" ++ template ++ "\")}","action=\"/articles/{id}\""),"name=\"title\"","name=\"typo\""),V.Error{"Unknown form field"})
    V.compile(driver,entry,Probe.replace(Probe.replace(source,"<form method","<input form=\"editor\" name=\"typo\" /><form id=\"editor\" method"),"name=\"title\" required","name=\"title\" readonly"),V.Error{"Unknown form field"})
    Probe.expect(String.contains(original,"maxlength=\"400\"") && String.contains(original,"{1,200}"),"Expected Unicode length constraints from the contract")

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
    +delete_contract : String = Probe.replace(contract, "  /articles/{id}:\n", "  /articles/{id}:\n    delete:\n      operationId: removeArticle\n      responses: {'204': {description: Done}}\n")
    +delete_view : String = Probe.replace(custom, "<a href={url(\"/articles/{id}\")}>Lire</a>",
      "<button hx-delete={url(\"/articles/{id}\")}>Remove</button>")
    Host.write(variant,delete_contract)
    V.compile(driver,entry,delete_view,V.Contains{"hx-delete=\"/articles/mon-article\""})
    V.edits(driver,entry,delete_view,[
      V.Edit{"hx-delete=", "data-hx-delete=", V.Contains{"data-hx-delete=\"/articles/mon-article\""}},
      V.Edit{"hx-delete=", "hx-patch=", V.Error{"Unknown OpenAPI route PATCH"}},
      V.Edit{"hx-delete={url(\"/articles/{id}\")}", "hx-delete={url(\"/articles/{id}?{oops}\")}", V.Error{"Unknown query parameter"}},
      V.Edit{"method=\"post\"", "method=\"post\" data-hx-delete=\"/elsewhere\"", V.Error{"cannot override its destination"}}])
    Host.write(variant,crossed())
    V.compile(driver,entry,Probe.replace(precedence,"~Unit, ~Api.route_newArticle()","~Api.NewArticlePath, ~Api.route_newArticle()"),V.Output{"/:section/new"})

def plain_contract() -> String:
  "openapi: 3.1.2\n" ++
  "info: {title: Plain Bend URLs, version: '1'}\n" ++
  "paths:\n" ++
  "  /articles/{id}:\n" ++
  "    parameters:\n" ++
  "      - {name: id, in: path, required: true, schema: {$ref: '#/components/schemas/ArticleId'}}\n" ++
  "    get:\n" ++
  "      operationId: showArticle\n" ++
  "      parameters:\n" ++
  "        - {name: page, in: query, schema: {$ref: '#/components/schemas/PageNumber'}}\n" ++
  "        - {name: order, in: query, schema: {$ref: '#/components/schemas/ArticleSort'}}\n" ++
  "      responses: {'200': {description: OK}}\n" ++
  "  /articles/{id}/publish:\n" ++
  "    parameters:\n" ++
  "      - {name: id, in: path, required: true, schema: {$ref: '#/components/schemas/ArticleId'}}\n" ++
  "    post:\n" ++
  "      operationId: publishArticle\n" ++
  "      responses: {'204': {description: Done}}\n" ++
  "  /required:\n" ++
  "    get:\n" ++
  "      operationId: requiredQuery\n" ++
  "      parameters:\n" ++
  "        - {name: q, in: query, required: true, schema: {type: string}}\n" ++
  "      responses: {'200': {description: OK}}\n" ++
  "components:\n" ++
  "  schemas:\n" ++
  "    ArticleId: {type: string, minLength: 1, pattern: '^[a-z0-9]+(-[a-z0-9]+)*$'}\n" ++
  "    PageNumber: {type: integer, minimum: 1, maximum: 4294967295}\n" ++
  "    ArticleSort: {type: string, enum: [recent, oldest]}\n"

def plain_bend_source() -> String:
  "import Base\n" ++
  "import ./bend_urls.yaml as Api\n\n" ++
  "# url(\"/missing\") inside line comment\n" ++
  "#{ url(\"/missing\") inside block comment #}\n\n" ++
  "def page_url(s: String) -> String:\n" ++
  "  s\n\n" ++
  "def links(+id: Api.ArticleId, page: Maybe<&2, Api.PageNumber>, sort_order: Maybe<&2, Api.ArticleSort>) -> String:\n" ++
  "  a = url(\"/articles/{id}\")\n" ++
  "  b = url(\"/articles/{id}?{page}&order={sort_order}\")\n" ++
  "  c = url(\n    \"/articles/{id}\"\n  )\n" ++
  "  lit = {\"url(\\\"/missing\\\")\" : String}\n" ++
  "  other = page_url(\"/missing\")\n" ++
  "  a ++ \" | \" ++ b ++ \" | \" ++ c ++ \" | \" ++ lit ++ \" | \" ++ other\n\n" ++
  "def main() -> String:\n" ++
  "  links(Api.ArticleId{\"mon-article\", Unit{}}, Some{Api.PageNumber{2, Unit{}}}, Some{Api.Recent{}})\n"

def shadowed_bend_source() -> String:
  "import Base\n" ++
  "import ./bend_urls.yaml as Api\n\n" ++
  "def url(s: String) -> String:\n" ++
  "  \"custom:\" ++ s\n\n" ++
  "def main() -> String:\n" ++
  "  url(\"/missing\")\n"

def helper_html_source() -> String:
  "import Base\n" ++
  "import bend-web-framework@0.1.2.0/Html.bend as Html\n" ++
  "import bend-web-framework@0.1.2.0/Text.bend as Text\n" ++
  "import ./bend_urls.yaml as Api\n\n" ++
  "def prefix(path: String) -> String:\n" ++
  "  \"/fr\" ++ path\n\n" ++
  "def article_href(id: Api.ArticleId, page: Maybe<&2, Api.PageNumber>, sort_order: Maybe<&2, Api.ArticleSort>) -> String:\n" ++
  "  url(\"/articles/{id}?{page}&order={sort_order}\")\n\n" ++
  "def view(+id: Api.ArticleId, page: Maybe<&2, Api.PageNumber>, sort_order: Maybe<&2, Api.ArticleSort>) -> Html.Html:\n" ++
  "  <>\n" ++
  "    <a href={prefix(url(\"/articles/{id}\"))}>Localized</a>\n" ++
  "    <a href={url(\"/articles/{id}\") ++ \"#top\"}>Anchored</a>\n" ++
  "    <a href={article_href(id, page, sort_order)}>Helper</a>\n" ++
  "    <form method=\"post\" action={url(\"/articles/{id}/publish\")}><button type=\"submit\">Publish</button></form>\n" ++
  "  </>\n\n" ++
  "def main() -> String:\n" ++
  "  Html.render(view(Api.ArticleId{\"mon-article\", Unit{}}, Some{Api.PageNumber{2, Unit{}}}, Some{Api.Recent{}}))\n"

def plain_urls(+driver: String, +tmp: String) -> IO(Unit):
  +bend_entry = tmp ++ "/PlainUrls.bend"
  +html_entry = tmp ++ "/HelperView.bend"
  +bend_src = plain_bend_source()
  +html_src = helper_html_source()
  do IO<Unit>:
    Host.write(tmp ++ "/bend_urls.yaml", plain_contract())
    V.compile(driver, bend_entry, bend_src,
      V.Output{"/articles/mon-article | /articles/mon-article?page=2&order=recent | /articles/mon-article | url(\"/missing\") | /missing"})
    V.edits(driver, bend_entry, bend_src, [
      V.Edit{"a = url(\"/articles/{id}\")", "a = url(\"/articles/{id}/publish\")", V.Error{"Unknown OpenAPI route GET /articles/{id}/publish"}},
      V.Edit{"a = url(\"/articles/{id}\")", "a = url(\"/does-not-exist\")", V.Error{"Unknown OpenAPI route GET /does-not-exist"}},
      V.Edit{"?{page}&order={sort_order}", "?{oops}", V.Error{"Unknown query parameter 'oops'"}},
      V.Edit{"a = url(\"/articles/{id}\")", "a = url(\"/required\")", V.Error{"Missing required query parameter 'q'"}},
      V.Edit{"Api.ArticleId{\"mon-article\", Unit{}}", "\"mon-article\"", V.Error{"ArticleId"}}])
    V.compile(driver, bend_entry, shadowed_bend_source(), V.Output{"custom:/missing"})
    +rendered : String <- page(driver, html_entry, html_src)
    Probe.expect(
      String.contains(rendered, "href=\"/fr/articles/mon-article\"") &&
      String.contains(rendered, "href=\"/articles/mon-article#top\"") &&
      String.contains(rendered, "href=\"/articles/mon-article?page=2&amp;order=recent\"") &&
      String.contains(rendered, "action=\"/articles/mon-article/publish\""),
      "Incorrect plain Bend URL rendering inside HTML: " ++ rendered)
    V.edits(driver, html_entry, html_src, [
      V.Edit{"prefix(url(\"/articles/{id}\"))", "prefix(url(\"/articles/{id}/publish\"))", V.Error{"Unknown OpenAPI route GET /articles/{id}/publish"}},
      V.Edit{"?{page}&order={sort_order}", "?{bad}", V.Error{"Unknown query parameter 'bad'"}}])

def check(+root: String, +tmp: String) -> IO(Unit):
  +driver = root ++ "/scripts/bwf"
  +entry = tmp ++ "/View.bend"
  do IO<Unit>:
    original : String <- Host.read(root ++ "/examples/openapi/Article.bend")
    +source : String = Probe.replace(original,"import ../../","import ../../../")
    view(driver,entry,source)
    contract : String <- Host.read(root ++ "/docs/examples/articles.openapi.yaml")
    precedence : String <- Host.read(root ++ "/tests/OpenApiTests/precedence.fixture.bend")
    variants(driver,entry,tmp ++ "/variant.yaml",contract,source,precedence)
    +wire : String <- Host.read(root ++ "/tests/OpenApiTests/wire.fixture.bend")
    V.compile(driver,entry,wire,V.Output{"<button hx-post=\"/articles/mon-article?page=2&amp;order=recent\">A B</button>"})
    V.edits(driver,entry,wire,[
      V.Edit{"order=recent","order=recent&order=oldest",V.Contains{"Duplicate scalar"}},
      V.Edit{"page=2","page=0",V.Contains{"Invalid UpdateArticlePage"}},
      V.Edit{"title=A+B","titel=X",V.Contains{"Unknown form field"}}])
    plain_urls(driver,tmp)
    Host.command("cp",[root ++ "/tests/OpenApiTests/form-controls.yaml",tmp ++ "/form-controls.yaml"])
    +controls : String <- Host.read(root ++ "/tests/OpenApiTests/form-controls.fixture.bend")
    V.compile(driver,entry,controls,V.Contains{"accepted 2 missing [tags] invalid [][tags][flag][priority] duplicate [replacement] short [replacement][note]"})
    V.edits(driver,entry,controls,[
      V.Edit{"name=\"priority\"","name=\"misspelled\"",V.Error{"Unknown form field"}},
      V.Edit{"value=\"b\"","value=\"z\"",V.Error{"outside the enum"}},
      V.Edit{"type=\"checkbox\"","type=\"checkbox\" value=\"on\"",V.Error{"checkbox value"}},
      V.Edit{"type=\"number\"","type=\"number\" min=\"3\" max=\"1\"",V.Error{"inverted HTML bounds"}}])
    V.compile(driver,entry,controls,V.Contains{"value=\"true\""})
    target : U32 & (String & String) <- Probe.command(driver,["test","--target","js","--entry",entry,"--output",tmp ++ "/form.js"],"")
    V.checked(V.Contains{"accepted 2 missing [tags] invalid [][tags][flag][priority] duplicate [replacement] short [replacement][note]"},target)
    Host.command("cp",[root ++ "/tests/OpenApiTests/live-form.yaml",tmp ++ "/live-form.yaml"])
    +live : String <- Host.read(root ++ "/tests/OpenApiTests/live-form.fixture.bend")
    V.compile(driver,entry,live,V.Contains{"hx-params=\"tags,count\"></form> one,two oops typed secret"})
    rendered : U32 & (String & String) <- Probe.command(driver,["test","--target","js","--entry",entry,"--output",tmp ++ "/live-form.js"],"")
    V.checked(V.Contains{"typed secret"},rendered)
    V.edits(driver,entry,live,[
      V.Edit{"def main() -> String:", "def expose(view: Api.EditView<Api.no_Edit_errors>) -> String:\n  Api.EditView{_,_,pin} = view\n  Form.value(~Api.EditBodyPinError,~Empty,pin)\n\ndef main() -> String:", V.Error{"Secret"}},
      V.Edit{"tags,count","tags,absent",V.Error{"Invalid BWF-Validate selection"}},
      V.Edit{"tags,count","count,count",V.Error{"Invalid BWF-Validate selection"}},
      V.Edit{"hx-post=\"/edit\"","hx-post=\"/other\"",V.Error{"cannot override its destination"}},
      V.Edit{"hx-post=","hx-params=\"*\" hx-post=",V.Error{"hx-params disagrees"}},
      V.Edit{"name=\"pin\"","name=\"pin\" value=\"bad\"",V.Error{"secret form control"}},
      V.Edit{"tags,count","*",V.Contains{"hx-params=\"*\""}}])
    IO.print("PASS OpenAPI HTML URL rendering, schema diagnostics and request round trip")
