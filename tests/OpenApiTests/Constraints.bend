import Base
import ../../scripts/Tooling/Syntax.bend as Lex
import ./Codecs.bend as Codecs
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../libs/json/Json.bend as Json

@unsafe
def count(+text: String, +marker: String) -> Nat:
  match text:
    case SNil{}: 0n
    case SCon{_, +rest}: Lex.select(Nat, String.starts_with(text, marker),
      _ => 1n+count(String.drop(text, String.length(marker)), marker), _ => count(rest, marker))

def headers(+text: String) -> IO(Unit):
  Probe.expect(String.starts_with(text, "/find?tag=a%20%2F&tag=&id=4&id=2\n/find?id=4\n!\n!\n9\nyes\n!\n") &&
    String.contains(text, "Content-Type: application/vnd.bwf.issue+json") && String.contains(text, "\"yes\"") &&
    String.contains(text, "HTTP/1.1 201") && String.contains(text, "HTTP/1.1 404") &&
    Nat.is_eq(count(text, "no default"), 2n) && Nat.is_eq(count(text, "no class"), 1n) &&
    String.contains(text, "Link: next\n") && String.contains(text, "X-Total: 3\n") &&
    String.contains(text, "Invalid Find200HeadersLinkValue"), "Unexpected HTTP query, status or header output: " ++ text)

def normalize(text: String) -> String:
  Probe.replace(text, "\r\n", "\n")

def rejected_result(result: U32 & (String & String)) -> IO(Unit):
  (status, (out, errors)) = result
  Probe.expect(Bool.not(U32.is_eq(status, 0)) && String.contains(out ++ errors, "header"), "Expected an invalid response header")

def rejected(+root: String, +tmp: String, +spec: String, name: String) -> IO(Unit):
  changed = Probe.replace(spec, "\"Link\":", Json.quote(name) ++ ": {\"schema\": {\"type\": \"string\"}}, \"Link\":")
  do IO<Unit>:
    Host.write(tmp ++ "/api.json", changed)
    result : U32 & (String & String) <- Probe.command(root ++ "/scripts/bwf", ["check", "--entry", tmp ++ "/Probe.bend"], "")
    rejected_result(result)

def check(+root: String, +tmp: String) -> IO(Unit):
  +fixtures = root ++ "/tests/OpenApiTests/"
  +entry = tmp ++ "/Probe.bend"
  do IO<Unit>:
    +spec : String <- Host.read(fixtures ++ "headers.json")
    program : String <- Host.read(fixtures ++ "headers.fixture.bend")
    Host.write(tmp ++ "/api.json", spec)
    Host.write(entry, program)
    reply : U32 & (String & String) <- Probe.command(root ++ "/scripts/bwf", ["test", "--entry", entry], "")
    body : String <- Host.process_result(reply)
    headers(normalize(body))
    rejected(root, tmp, spec, "link")
    rejected(root, tmp, spec, "Content-Length")
    Codecs.run(root, tmp, fixtures ++ "constraints.jsonl")
    IO.print("PASS collection, enum and numeric constraints, unions, OpenAPI 3.0 nullable, HTTP query and response headers")
