import Base
import ../json/Json.bend as Json

def path_segments(parts: List<&2, String>) -> List<&2, String>:
  match parts:
    case Nil{}: []
    case SCon{':', name} <> rest: ("{" ++ name ++ "}") <> path_segments(rest)
    case p <> rest: p <> path_segments(rest)

def parameters(parts: List<&2, String>) -> List<&2, Json.Json>:
  match parts:
    case Nil{}: []
    case SCon{':', name} <> rest:
      Json.Obj{[("name", Json.Str{name}), ("in", Json.Str{"path"}), ("required", Json.Boolean{True{}}), ("schema", Json.Obj{[("type", Json.Str{"string"})]})]} <> parameters(rest)
    case p <> rest: parameters(rest)

def operation(pattern: String, summary: String, response_schema: Json.Json) -> Json.Json:
  Json.Obj{[("summary", Json.Str{summary}), ("parameters", Json.Arr{parameters(String.split(pattern, '/'))}), ("responses", Json.Obj{[("200", Json.Obj{[("description", Json.Str{"Success"}), ("content", Json.Obj{[("application/json", Json.Obj{[("schema", response_schema)]})]})]})]})]}

def endpoint(method: String, +pattern: String, summary: String, response_schema: Json.Json) -> Sigma<&2, &2, String, _ => Json.Json>:
  (String.join(path_segments(String.split(pattern, '/')), "/"), Json.Obj{[(String.to_lower(method), operation(pattern, summary, response_schema))]})

def document(title: String, version: String, paths: List<&2, Sigma<&2, &2, String, _ => Json.Json>>) -> Json.Json:
  Json.Obj{[("openapi", Json.Str{"3.1.0"}), ("info", Json.Obj{[("title", Json.Str{title}), ("version", Json.Str{version})]}), ("paths", Json.Obj{paths})]}
