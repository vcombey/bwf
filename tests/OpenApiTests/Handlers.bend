import Base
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

def method_case(+root: String, +version: String, fields: String, +expected: String) -> IO(Unit):
  spec = "{\"openapi\":" ++ Json.quote(version) ++ ",\"info\":{\"title\":\"Test\",\"version\":\"1\"},\"paths\":{\"/articles\":{" ++ fields ++ "}}}"
  do IO<Unit>:
    result : U32 & (String & String) <- Probe.command(root ++ "/scripts/bend-tool", ["OpenApi", "--worker", root], "[\"compile\"," ++ spec ++ "]\n")
    +output : String <- Host.process_result(result)
    Probe.expect(String.contains(output, expected), version ++ ": expected " ++ expected ++ " in " ++ output)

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

def handlers(+root: String, +tmp: String) -> IO(Unit):
  +driver = root ++ "/scripts/bwf"
  +entry = tmp ++ "/Test.bend"
  +fixtures = root ++ "/tests/OpenApiTests"
  +payload : String = "{\"text\":\"a & b\",\"labels\":[\"x\",\"y\"],\"urgent\":true}"
  +empty : String = "{\"text\":\"\",\"labels\":[]}"
  do IO<Unit>:
    query_methods(root)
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
      V.Edit{"Api.Store201{record}", "Api.Store303{Contract.To{Api.url_store()}}", V.Error{"Destination"}},
      V.Edit{"Api.Store201{record}", "Api.Store303{Contract.To{Api.ToView{}}}", V.Output{payload}},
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
