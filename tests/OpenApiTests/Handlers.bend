import Base
import ../../libs/http/Text.bend as Text
import ./ViewProbe.bend as V
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../libs/json/Json.bend as Json

def body_case(+driver: String, +entry: String, +source: String, input: String, expected: String) -> IO(Unit):
  # Json.quote supplies the escape sequences needed inside the Bend HTTP request literal.
  +quoted = Json.quote(input)
  escaped = String.take(String.drop(quoted, 1n), Nat.sub(String.length(quoted), 2n))
  V.compile(driver, entry, Probe.replace(source, "{{body}}", escaped), V.Output{expected})

def verify_comments(reply: Json.Json) -> IO(Unit):
  match reply:
    case Json.Arr{Json.Str{"ok"} <> Json.Arr{Json.Str{source} <> _ <> Nil{}} <> Nil{}}:
      Probe.expect(String.contains(source, "# A message sent to the service.\n# text: Message body.\n#   Keep spaces as supplied by the sender.\ntype Message is Data:"),
        "Expected OpenAPI descriptions above the generated Message record")
    case _: IO.die(Unit, 1, "Expected generated source for the documented OpenAPI schema")

def schema_comments(+root: String, fixture: String) -> IO(Unit):
  do IO<Unit>:
    spec : String <- Host.read(fixture)
    result : U32 & (String & String) <- Probe.command(root ++ "/scripts/bend-tool",
      ["OpenApi", "--worker", root], "[\"compile\"," ++ Probe.replace(String.trim(spec), "\n", " ") ++ "]\n")
    output : String <- Host.process_result(result)
    reply : Json.Json <- Probe.parse(Json.parse(String.trim(output)))
    verify_comments(reply)

def method_output(+root: String, version: String, fields: String) -> IO(String):
  spec = "{\"openapi\":" ++ Json.quote(version) ++ ",\"info\":{\"title\":\"Test\",\"version\":\"1\"},\"paths\":{\"/articles\":{" ++ fields ++ "}}}"
  do IO<String>:
    result : U32 & (String & String) <- Probe.command(root ++ "/scripts/bend-tool", ["OpenApi", "--worker", root], "[\"compile\"," ++ spec ++ "]\n")
    Host.process_result(result)

def method_case(root: String, +version: String, fields: String, +expected: String) -> IO(Unit):
  do IO<Unit>:
    +output : String <- method_output(root, version, fields)
    Probe.expect(String.contains(output, expected), version ++ ": expected " ++ expected ++ " in " ++ output)

def required_rows(+root: String) -> IO(Unit):
  +start : String = "\"post\":{\"operationId\":\"publish\",\"responses\":{\"500\":{\"description\":\"Failure\"}"
  +custom : String = ",\"404\":{\"description\":\"Missing\",\"content\":{\"application/json\":{\"schema\":{\"type\":\"string\"}}"
  do IO<Unit>:
    method_case(root, "3.1.0", start ++ "}}", "query, Publish500{}, Publish500{}")
    method_case(root, "3.1.0", start ++ ",\"404\":{\"description\":\"Missing\"}}}", "query, Publish404{}, Publish500{}")
    +json : String <- method_output(root, "3.1.0", start ++ custom ++ "}}}}")
    Probe.expect(String.contains(json, "def attempt_Publish") && Bool.not(String.contains(json, "def require_Publish")), "A custom JSON 404 needs an explicit response")
    +mixed : String <- method_output(root, "3.1.0", start ++ custom ++ ",\"text/html\":{\"schema\":{\"type\":\"string\"}}}}}}")
    Probe.expect(String.contains(mixed, "def attempt_Publish") && Bool.not(String.contains(mixed, "def require_Publish")), "A negotiated custom 404 needs an explicit response")

def query_methods(+root: String) -> IO(Unit):
  +op : String = "{\"operationId\":\"searchArticles\",\"responses\":{\"200\":{\"description\":\"OK\"}}}"
  +direct = "\"query\":" ++ op
  +extension = "\"x-oai-additionalOperations\":{\"QUERY\":" ++ op ++ "}"
  do IO<Unit>:
    method_case(root, "3.2.1", direct, "\"QUERY /articles\":")
    method_case(root, "3.1.0", extension, "\"QUERY /articles\":")
    method_case(root, "3.0.4", extension, "\"QUERY /articles\":")
    method_case(root, "3.1.0", direct, "query requires OpenAPI 3.2")
    method_case(root, "3.2.1", "\"additionalOperations\":{\"REPORT\":" ++ op ++ "}", "\"REPORT /articles\":")
    method_case(root, "3.2.1", "\"additionalOperations\":{\"QUERY\":" ++ op ++ "}", "Use the fixed OpenAPI field")
    method_case(root, "3.3.0", direct, "Expected OpenAPI")

def bodyless_negotiation(+root: String, +dir: String) -> IO(Unit):
  +method : String = "\"delete\":{\"operationId\":\"remove\",\"responses\":{\"204\":{\"description\":\"Deleted\"}}}"
  +file = dir ++ "/routes/articles/delete.bend"
  +main = dir ++ "/main.bend"
  +api = dir ++ "/Gen/Types.bend"
  +imports : String = "import Base\nimport ../../Gen/Types.bend as Api\nimport bend-web-framework@0.1.2.0/Controller.bend as Controller\nimport bend-web-framework@0.1.2.0/Accept.bend as Media\n"
  +body : String = ") -> IO(Api.RemoveResponse):\n  do IO<Api.RemoveResponse>:\n    return Api.Remove204{}\n"
  do IO<Unit>:
    method_case(root, "3.2.1", method, "Controller.Config -> IO(RemoveResponse)")
    Host.command("mkdir",["-p",dir ++ "/routes/articles"])
    Host.write(dir ++ "/openapi.json","{\"openapi\":\"3.2.1\",\"info\":{\"title\":\"Test\",\"version\":\"1\"},\"paths\":{\"/articles\":{" ++ method ++ "}}}")
    Host.write(main,"import Base\nimport ./Gen/Routes.bend as Routes\n\ndef main() -> String:\n  \"ok\"\n")
    Host.write(file,imports ++ "\ndef action(config: Controller.Config,\n  choice: Media.Representation" ++ body)
    Host.command(root ++ "/scripts/bwf",["check","--entry",main])
    typed : String <- Host.read(api)
    Probe.expect(String.contains(typed,"@representation:Contract.Representation -> IO(RemoveResponse)"),"Expected format from the action signature")
    Host.write(file,imports ++ "\n# def action(config: Controller.Config, format: Media.Representation)\ndef helper(format: Media.Representation) -> String:\n  \"unused\"\n\ndef action(config: Controller.Config" ++ body)
    Host.command(root ++ "/scripts/bwf",["check","--entry",main])
    plain : String <- Host.read(api)
    Probe.expect(String.contains(plain,"Controller.Config -> IO(RemoveResponse)"),"Only action can request a format")

def sync_form(+root: String, +dir: String, folder: String, source: String) -> IO(Unit):
  +file = dir ++ "/routes/" ++ folder ++ "/post.bend"
  do IO<Unit>:
    Host.command("mkdir",["-p",dir])
    Host.write(dir ++ "/openapi.yaml",source)
    Host.command(root ++ "/scripts/bend-tool",["OpenApi","--sync",root,dir])
    +generated : String <- Host.read(file)
    Probe.expect(String.contains(generated,"/Gen/Types.bend as Gen\n") && Bool.not(String.contains(generated,"def form()")) && String.contains(generated,"def form_html(form: Gen.EditView<Gen.no_Edit_errors>)"), "Unexpected form mode for " ++ dir)
    Host.write(dir ++ "/Main.bend","import Base\nimport ./Gen/Routes.bend as GenRoutes\n\ndef main() -> String:\n  \"ok\"\n")
    Host.command(root ++ "/scripts/bwf",["check","--entry",dir ++ "/Main.bend"])

# Same HTML responses as the live form, but an existing plain POST.
def ordinary(+root: String, +dir: String, source: String) -> IO(Unit):
  +entry = dir ++ "/main.bend"
  +file = dir ++ "/routes/edit/post.bend"
  +imports : String = "import Base\nimport ../../Gen/Types.bend as Api\nimport bend-web-framework@0.1.2.0/Controller.bend as Controller\nimport bend-web-framework@0.1.2.0/Html.bend as Html\n"
  +action : String = "\ndef action(context: Controller.Context, input: Api.EditBody) -> IO(Api.EditResponse):\n  do IO<Api.EditResponse>:\n    return Api.Edit200{<p>Saved</p>}\n"
  do IO<Unit>:
    Host.command("mkdir",["-p",dir ++ "/routes/edit"])
    Host.write(dir ++ "/openapi.yaml",source)
    Host.write(entry,"import Base\nimport ./Gen/Routes.bend as Routes\n\ndef main() -> String:\n  \"ok\"\n")
    Host.write(file,imports ++ "# Api.EditView<Api.no_Edit_errors>\n" ++ action)
    Host.command(root ++ "/scripts/bwf",["check","--entry",entry])
    plain : String <- Host.read(dir ++ "/Gen/Types.bend")
    Probe.expect(String.contains(plain,"Controller.Context -> EditBody -> IO(EditResponse)"), "Ordinary POST treated as validation")
    Host.write(file,imports ++ "\ndef render(form: Api.EditView<Api.no_Edit_errors>) -> Html.Html:\n  <p>Edit</p>\n" ++ action)
    Host.command(root ++ "/scripts/bwf",["check","--entry",entry])
    live : String <- Host.read(dir ++ "/Gen/Types.bend")
    Probe.expect(String.contains(live,"def EditFormHandler()"), "Typed renderer did not enable validation")

def submission(+root: String, +fixtures: String, +dir: String) -> IO(Unit):
  +entry = dir ++ "/main.bend"
  +route = dir ++ "/routes/edit/post.bend"
  +imports : String = "import Base\nimport ../../Gen/Types.bend as Api\nimport bend-web-framework@0.1.2.0/Controller.bend as Controller\nimport bend-web-framework@0.1.2.0/Form.bend as Fields\n"
  +signature : String = "\ndef action(context: Controller.Context, input: "
  +body : String = ") -> IO(Api.EditResponse):\n  do IO<Api.EditResponse>:\n    return Api.Edit204{}\n"
  do IO<Unit>:
    Host.command("mkdir",["-p",dir ++ "/routes/edit"])
    Host.command("cp",[fixtures ++ "/form-controls.yaml",dir ++ "/openapi.yaml"])
    Host.write(entry,"import Base\nimport ./Gen/Routes.bend as Routes\n\ndef main() -> String:\n  \"ok\"\n")
    Host.write(route,imports ++ signature ++ "Fields.Submission<Api.EditBody>" ++ body)
    Host.command(root ++ "/scripts/bwf",["check","--entry",entry])
    detailed : String <- Host.read(dir ++ "/Gen/Types.bend")
    Probe.expect(String.contains(detailed,"Controller.Context -> Form.Submission<EditBody> ->"), "Expected field errors from the action's body type")
    Host.write(route,imports ++ "# Fields.Submission<Api.EditBody>\n" ++ signature ++ "Api.EditBody" ++ body)
    Host.command(root ++ "/scripts/bwf",["check","--entry",entry])
    plain : String <- Host.read(dir ++ "/Gen/Types.bend")
    Probe.expect(String.contains(plain,"Controller.Context -> EditBody ->"), "Expected an ordinary form after changing only the action")

def generated_imports(+root: String, +dir: String, service: String, second: String) -> IO(Unit):
  +nested = dir ++ "/sub"
  +entry = nested ++ "/Page.bend"
  +code = "import Base\nimport ../Gen/Types.bend as Current\nimport ../edit.yaml as Secondary\nimport ../Gen/Messages.bend as Words\n" ++
    "def main() -> String:\n  url(\"/\") ++ url(\"/edit\") ++ Words.ok(Words.default_locale())\n"
  do IO<Unit>:
    Host.command("mkdir",["-p",nested])
    Host.write(dir ++ "/openapi.json",service)
    Host.write(dir ++ "/edit.yaml",Probe.replace(second,"  /edit:","  /edit:\n    get: {operationId: editor, responses: {'200': {description: OK}}}"))
    Host.write(dir ++ "/messages.mf2.json","{\"default\":\"en\",\"locales\":{\"en\":{\"ok\":\"OK\"}}}")
    V.compile(root ++ "/scripts/bwf",entry,code,V.Output{"//editOK"})
    +api : String <- Host.read(dir ++ "/Gen/Types.bend")
    Probe.expect(String.contains(api,"type Destination is Data:") &&
      Bool.not(String.contains(api,"def path_") || String.contains(api,"def url_") || String.contains(api,"def target_")),
      "Expected typed destinations without per-operation URL helpers")
    Host.write(entry,"import Base\nimport ../Gen/Types.bend as Current\nimport ../Gen/Messages.bend as Words\n\ndef main() -> String:\n  Current.location(Current.ToView{}) ++ Words.ok(Words.default_locale())\n")
    # Call Bend directly, without the Bwf driver or any import rewriting.
    direct : U32 & (String & String) <- Probe.command(root ++ "/.bwf/toolchains/2.0.41/bin/bend",[entry],"")
    V.checked(V.Output{"/OK"},direct)

def two_forms(+root: String, +fixtures: String, +dir: String) -> IO(Unit):
  +entry = dir ++ "/main.bend"
  do IO<Unit>:
    Host.command("mkdir",["-p",dir ++ "/routes/edit",dir ++ "/routes/other"])
    Host.command("cp",[fixtures ++ "/two-forms.yaml",dir ++ "/openapi.yaml"])
    Host.command("cp",[fixtures ++ "/two-forms.main.bend.in",entry])
    Host.command("cp",[fixtures ++ "/two-forms.other.bend.in",dir ++ "/routes/other/get.bend"])
    Host.command("cp",[fixtures ++ "/two-forms.get.bend.in",dir ++ "/routes/edit/get.bend"])
    Host.command(root ++ "/scripts/bend-tool",["OpenApi","--sync",root,dir])
    post : String <- Host.read(dir ++ "/routes/send/post.bend")
    Probe.expect(Bool.not(String.contains(post,"form_html")), "Typed GET already renders the form")
    result : U32 & (String & String) <- Probe.command(root ++ "/scripts/bwf",["test","--entry",entry,"--target","js","--output",dir ++ "/forms.js"],"")
    V.checked(V.Contains{"PASS independent form states on a single GET"},result)

def json_validation(+root: String, +fixtures: String, +dir: String) -> IO(Unit):
  +entry = dir ++ "/main.bend"
  do IO<Unit>:
    Host.command("mkdir",["-p",dir ++ "/routes/save"])
    Host.command("cp",[fixtures ++ "/validate-json.yaml",dir ++ "/openapi.yaml"])
    Host.command("cp",[fixtures ++ "/validate-json.main.bend.in",entry])
    Host.command("cp",[fixtures ++ "/validate-json.post.bend.in",dir ++ "/routes/save/post.bend"])
    Host.write(dir ++ "/messages.mf2.json","{\"default\":\"fr\",\"locales\":{\"fr\":{\"invalid_title\":\"Titre invalide\"}}}")
    result : U32 & (String & String) <- Probe.command(root ++ "/scripts/bwf",["test","--entry",entry,"--target","js","--output",dir ++ "/validation.js"],"")
    V.checked(V.Contains{"PASS JSON validation without a GET page"},result)

def handlers(+root: String, +tmp: String) -> IO(Unit):
  +driver = root ++ "/scripts/bwf"
  +entry = tmp ++ "/Test.bend"
  +fixtures = root ++ "/tests/OpenApiTests"
  +payload : String = "{\"text\":\"a & b\",\"labels\":[\"x\",\"y\"],\"urgent\":true}"
  +empty : String = "{\"text\":\"\",\"labels\":[]}"
  do IO<Unit>:
    +form : String <- Host.read(fixtures ++ "/live-form.yaml")
    service : String <- Host.read(fixtures ++ "/service.json")
    submission(root,fixtures,tmp ++ "/submission")
    two_forms(root,fixtures,tmp ++ "/two-forms")
    json_validation(root,fixtures,tmp ++ "/json-only")
    generated_imports(root,tmp ++ "/generated",service,form)
    sync_form(root,tmp ++ "/inferred","edit",form)
    sync_form(root,tmp ++ "/captures","edit/_id",Probe.replace(Probe.replace(form,"/edit:","/edit/{id}:"),"operationId: edit",
      "operationId: edit\n      parameters: [{name: id, in: path, required: true, schema: {type: string}}, {name: q, in: query, schema: {type: string}}]"))
    ordinary(root,tmp ++ "/ordinary",form)
    query_methods(root)
    required_rows(root)
    bodyless_negotiation(root,tmp ++ "/bodyless")
    schema_comments(root, fixtures ++ "/service.json")
    Host.command("cp", [fixtures ++ "/service.json", tmp ++ "/service.json"])
    +template : String <- Host.read(fixtures ++ "/Handler.template.bend")
    body_case(driver, entry, template, payload, payload)
    body_case(driver, entry, template, empty, empty)
    body_case(driver, entry, template, "{\"text\":\"missing labels\"}", "rejected")
    body_case(driver, entry, template, "{\"text\":\"a\",\"labels\":[],\"urgent\":\"yes\"}", "rejected")
    body_case(driver, entry, template, "{\"text\":\"a\",\"labels\":[],\"extra\":1}", "rejected")
    +quoted : String = Json.quote(payload)
    +source : String = Probe.replace(template, "{{body}}", String.take(String.drop(quoted, 1n), Nat.sub(String.length(quoted), 2n)))
    V.edits(driver, entry, source, [
      V.Edit{"application/json;", "text/plain;", V.Output{"rejected"}},
      V.Edit{"case Api.OnStore{}: store", "case Api.OnStore{}: view", V.Error{"expected"}},
      V.Edit{"    case Api.OnStore{}: store\n", "", V.Error{"OnStore"}},
      V.Edit{"Api.Store201{record}", "Api.Store201{\"invalid\"}", V.Error{"Message"}},
      V.Edit{"Api.Store201{record}", "Api.Store303{Contract.To{\"/\"}}", V.Error{"Destination"}},
      V.Edit{"Api.Store201{record}", "Api.Store303{Contract.To{url(\"/messages\")}}", V.Error{"Unknown OpenAPI route GET /messages"}},
      V.Edit{"Api.Store201{record}", "Api.Store303{Contract.To{url(\"/\")}}", V.Output{payload}},
      V.Edit{"Api.Store201{record}", "Api.View200{\"invalid\"}", V.Error{"StoreResponse"}}])
    Host.command("cp", [fixtures ++ "/negotiation.json", tmp ++ "/negotiation.json"])
    +negotiation : String <- Host.read(fixtures ++ "/negotiation.fixture.bend")
    V.edits(driver, entry, negotiation, [
      V.Edit{"Api.Preview200{\"JSON page\", headers}", "Api.Preview200{page(), headers}", V.Error{"String"}}])
    # The simulated DB failure emits a structured log through the BWF runtime.
    Host.write(entry, negotiation)
    checked : U32 & (String & String) <- Probe.command(driver, ["test", "--entry", entry, "--target", "js", "--output", tmp ++ "/negotiation.js"], "")
    V.checked(V.Contains{"PASS negotiation for HTML, fragments, history restore, JSON and Auto Refresh"},checked)
    +service : String <- Host.read(fixtures ++ "/service.json")
    +annotated : String = Probe.replace(service, "\"operationId\": \"store\",", "\"operationId\": \"store\", \"x-bwf-mcp\": true,")
    fixture : String <- Host.read(fixtures ++ "/mcp.fixture.bend")
    Host.write(tmp ++ "/service.json", annotated)
    Host.write(entry, fixture)
    mcp : U32 & (String & String) <- Probe.command(driver, ["test", "--entry", entry, "--target", "js", "--output", tmp ++ "/mcp.js"], "")
    V.checked(V.Contains{"PASS MCP projection and dispatch"}, mcp)
    IO.print("PASS OpenAPI exhaustive dispatch, typed replies, JSON request and response codecs")
