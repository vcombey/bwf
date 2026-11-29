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

def handlers(+root: String, +tmp: String) -> IO(Unit):
  +driver = root ++ "/scripts/bwf"
  +entry = tmp ++ "/Test.bend"
  +fixtures = root ++ "/tests/OpenApiTests"
  +payload : String = "{\"text\":\"a & b\",\"labels\":[\"x\",\"y\"],\"urgent\":true}"
  +empty : String = "{\"text\":\"\",\"labels\":[]}"
  do IO<Unit>:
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
    negotiation : String <- Host.read(fixtures ++ "/negotiation.fixture.bend")
    V.edits(driver, entry, negotiation, [
      V.Edit{"Api.Preview200{\"JSON page\", headers}", "Api.Preview200{page(), headers}", V.Error{"String"}}])
    V.compile(driver, entry, negotiation, V.Output{"PASS negotiation for HTML, fragments, history restore, JSON and Auto Refresh"})
    IO.print("PASS OpenAPI exhaustive dispatch, typed replies, JSON request and response codecs")
