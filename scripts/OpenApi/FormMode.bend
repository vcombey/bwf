import Base
import ../OpenApiCode/SchemaGraph.bend as Graph
import ../Tooling/Document.bend as Doc
import ../Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json
import ../../libs/http/Text.bend as Text

# Route discovery and contract compilation must choose the same handler, even
# when the body or a response is shared via a local reference.
def unwrap(result: Graph.ResultNode) -> Json.Json:
  match result:
    case Done{Graph.Node{_,value,_}}: value
    case Fail{_}: Json.Null{}

def resolved(raw: Json.Json, +doc: Json.Json) -> Json.Json:
  unwrap(Graph.resolve(raw,doc,String.starts_with(Doc.text(Doc.get(doc,"openapi")),"3.0."),[],Json.Null{}))

def schema(raw: Json.Json, +doc: Json.Json) -> Json.Json:
  unwrap(Graph.schema(raw,doc,String.starts_with(Doc.text(Doc.get(doc,"openapi")),"3.0."),[]))

def issue_list(+array: Json.Json, doc: Json.Json) -> Bool:
  +issue = Doc.get(schema(Doc.get(array,"items"),doc),"properties")
  String.eq(Doc.text(Doc.get(array,"type")),"array") &&
    String.eq(Doc.text(Doc.get(Doc.get(issue,"field"),"type")),"string") &&
    String.eq(Doc.text(Doc.get(Doc.get(issue,"code"),"type")),"string") &&
    String.eq(Doc.text(Doc.get(Doc.get(issue,"message"),"type")),"string")

def result_shape(content: Json.Json, +doc: Json.Json) -> Bool:
  +body = schema(Doc.get(Doc.get(content,"application/json"),"schema"),doc)
  +props = Doc.get(body,"properties")
  +array = schema(Doc.get(props,"errors"),doc)
  String.eq(Doc.text(Doc.get(Doc.get(props,"valid"),"type")),"boolean") && issue_list(array,doc)

def array_errors(response: Json.Json, +doc: Json.Json) -> Bool:
  issue_list(schema(Doc.get(Doc.get(Doc.get(response,"content"),"application/json"),"schema"),doc),doc)

def feedback(+response: Json.Json, +doc: Json.Json, rejected: Bool) -> Bool:
  +content = Doc.get(response,"content")
  +json = Doc.exists(Doc.get(content,"application/json"))
  List.is_empty(&2,Sigma<&2,&2,String,_ => Json.Json>,Graph.object(Doc.get(response,"headers"))) &&
    (Doc.exists(Doc.get(content,"text/html")) || json) && (Bool.not(json) || result_shape(content,doc) || (rejected && array_errors(response,doc)))

def has_fields(+content: Json.Json, +doc: Json.Json) -> Bool:
  +media = Maybe.default(&2,Json.Json,Json.field(content,"application/x-www-form-urlencoded"),Doc.get(content,"application/json"))
  +record = schema(Doc.get(media,"schema"),doc)
  Bool.not(List.is_empty(&2,Sigma<&2,&2,String,_ => Json.Json>,Graph.object(Doc.get(record,"properties"))))

def same_media(+ok: Json.Json, +invalid: Json.Json, +media: String) -> Bool:
  +present = Doc.exists(Doc.get(Doc.get(invalid,"content"),media))
  Text.choose(Bool,Doc.exists(Doc.get(Doc.get(ok,"content"),media)),present,Bool.not(present))

def compatible(method: String, +spec: Json.Json, +doc: Json.Json) -> Bool:
  +responses = Doc.get(spec,"responses")
  Lex.select(Bool,String.eq(String.to_upper(method),"POST") && Doc.exists(Doc.get(spec,"requestBody")) &&
    Doc.exists(Doc.get(responses,"200")) && Doc.exists(Doc.get(responses,"422")),_ =>
    +ok = resolved(Doc.get(responses,"200"),doc)
    +invalid = resolved(Doc.get(responses,"422"),doc)
    has_fields(Doc.get(resolved(Doc.get(spec,"requestBody"),doc),"content"),doc) &&
      feedback(ok,doc,False{}) && feedback(invalid,doc,True{}) &&
      same_media(ok,invalid,"text/html") && same_media(ok,invalid,"application/json"),
    _ => False{})

# Standalone contract imports and missing controllers (bwf sync) have no
# signature yet. Existing HTML actions need an actual typed form view.
def enabled(+name: String, +dispatch: Json.Json, pages: List<&2, Json.Json>) -> Bool:
  Bool.not(Doc.exists(Doc.get(dispatch,"views"))) ||
    Doc.contains(Doc.items(Doc.get(dispatch,"views")),name) || Doc.contains(pages,name)
