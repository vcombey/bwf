import Base
import ../../scripts/Tooling/JsonEqual.bend as JsonEqual
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json
import ../../libs/http/Text.bend as Text

def Members() -> Data:
  List<&2, Sigma<&2, &2, String, _ => Json.Json>>

def members(value: Json.Json) -> Members:
  match value:
    case Json.Obj{xs}: xs
    case _: []

def render(value: Json.Json) -> String:
  Result.default(&2, &2, String, String, Json.render(value), "!")

def ref(name: String) -> Json.Json:
  Json.Obj{[("$ref", Json.Str{"#/components/schemas/" ++ String.join(String.split(String.join(String.split(name, '~'), "~0"), '/'), "~1")})]}

def properties(+fields: Members) -> Json.Json:
  Json.Obj{[("type", Json.Str{"object"}), ("properties", Json.Obj{fields}), ("additionalProperties", Json.Boolean{False{}})]}

type Models is Data:
  Models{schemas: Members, fields: Members}

def models(names: List<&2, String>, +index: U32, schemas: Members, fields: Members) -> Models:
  match names:
    case Nil{}: Models{schemas, fields}
    case name <> rest:
      +label = "TestEnvelope" ++ U32.show(index)
      envelope : Json.Json = Json.Obj{[("type", Json.Str{"object"}), ("required", Json.Arr{[Json.Str{"payload"}]}),
        ("properties", Json.Obj{[("payload", ref(name))]})]}
      models(rest, U32.add(index, 1), (label, envelope) <> schemas, ("v" ++ U32.show(index), ref(label)) <> fields)

def contract(model: Models, version: String) -> Json.Json:
  Models{schemas, fields} = model
  +media : Json.Json = Json.Obj{[("application/json", Json.Obj{[("schema", ref("Batch"))]})]}
  response : Json.Json = Json.Obj{[("description", Json.Str{"OK"}), ("content", media)]}
  post : Json.Json = Json.Obj{[("operationId", Json.Str{"test/codec-0"}),
    ("requestBody", Json.Obj{[("required", Json.Boolean{True{}}), ("content", media)]}),
    ("responses", Json.Obj{[("200", response)]})]}
  Json.Obj{[("openapi", Json.Str{version}), ("info", Json.Obj{[("version", Json.Str{"1"}), ("title", Json.Str{"Codec properties"})]}),
    ("components", Json.Obj{[("schemas", Json.Obj{("Batch", properties(fields)) <> schemas})]}),
    ("paths", Json.Obj{[("/probe", Json.Obj{[("post", post)]})]})]}

type Row is Data:
  Row{input: String, expected: Json.Json}

def row(input: Json.Json) -> IO(Row):
  match input:
    case Json.Arr{Json.Number{i} <> Json.Str{raw} <> +expected <> Nil{}}:
      +field = "v" ++ i
      return_row : Row = Row{"{" ++ Json.quote(field) ++ ":" ++ raw ++ "}",
        Text.choose(Json.Json, Doc.exists(expected), Json.Obj{[(field, expected)]}, Json.Null{})}
      do IO<Row>:
        return return_row
    case _: IO.die(Row, 1, "Invalid JSON codec case")

def inputs(rows: List<&2, Row>) -> List<&2, String>:
  match rows:
    case Nil{}: []
    case Row{text, _} <> rest: text <> inputs(rest)

def verify(+value: Json.Json, +answer: String, original: String) -> IO(Unit):
  match value:
    case Json.Null{}: Probe.expect(String.eq(answer, "!"), "Expected rejected codec input " ++ original)
    case _:
      do IO<Unit>:
        got : Json.Json <- Probe.parse(Json.parse(answer))
        Probe.expect(JsonEqual.equal(value, got), "Unexpected decoded value for " ++ original ++ ": " ++ answer)

def answers(rows: List<&2, Row>, output: List<&2, String>) -> IO(Unit):
  match rows output:
    case Nil{} Nil{}:
      do IO<Unit>:
        return Unit{}
    case Row{original, expected} <> rest answer <> more:
      do IO<Unit>:
        verify(expected, answer, original)
        answers(rest, more)
    case _ _: IO.die(Unit, 1, "Codec output count differs from its input count")

def batch(+root: String, +tmp: String, +spec: Json.Json, +rows: List<&2, Row>) -> IO(Unit):
  +driver = root ++ "/scripts/bwf"
  +entry = tmp ++ "/Probe.bend"
  document = contract(models(Doc.strings(Doc.items(Doc.get(spec, "models"))), 0, members(Doc.get(spec, "schemas")), []),
                      Doc.text(Doc.get(spec, "version")))
  do IO<Unit>:
    Host.write(tmp ++ "/api.json", render(document))
    result : U32 & (String & String) <- Probe.command("env",
      ["BWF_OPENAPI_CASES=" ++ String.join(inputs(rows), "\n"), driver, "test", "--entry", entry], "")
    out : String <- Host.process_result(result)
    answers(rows, String.lines(String.trim(out)))

def flush(+root: String, +tmp: String, spec: Json.Json, rows: List<&2, Row>) -> IO(Unit):
  match rows:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case _: batch(root, tmp, spec, List.reverse(&2, Row, rows))

@unsafe
def batches(lines: List<&2, String>, +root: String, +tmp: String, +spec: Json.Json, +rows: List<&2, Row>) -> IO(Unit):
  match lines:
    case Nil{}: flush(root, tmp, spec, rows)
    case "" <> rest: batches(rest, root, tmp, spec, rows)
    case +line <> +rest:
      do IO<Unit>:
        +value : Json.Json <- Probe.parse(Json.parse(line))
        Lex.select(IO(Unit), String.starts_with(line, "{"), _ =>
          do IO<Unit>:
            flush(root, tmp, spec, rows)
            batches(rest, root, tmp, value, []), _ =>
          do IO<Unit>:
            item : Row <- row(value)
            batches(rest, root, tmp, spec, item <> rows))

def run(+root: String, +tmp: String, data: String) -> IO(Unit):
  do IO<Unit>:
    probe : String <- Host.read(root ++ "/tests/OpenApiTests/codecs.fixture.bend")
    Host.write(tmp ++ "/Probe.bend", probe)
    samples : String <- Host.read(data)
    batches(String.lines(samples), root, tmp, Json.Null{}, [])
