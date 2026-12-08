import Base
import ./ServerLog.bend as Log
import ../../libs/http/Http.bend as Http
import ../../libs/http/Text.bend as Text

type Route<-A: Data> is Type:
  Route{method: String, pattern: String, decode: List<&2, Text.Field> -> Result<&2, &2, String, A>, encode: A -> List<&2, Text.Field>}

def static(method: String, path: String) -> Route<Unit>:
  Route{method, path, fields => Done{Unit{}}, value => []}

def capture_part(dynamic: Bool, pattern: String, actual: String) -> Result<&2, &2, String, List<&2, Text.Field>>:
  match dynamic:
    case True{}:
      do Result<&2, &2, String, List<&2, Text.Field>>:
        decoded : String <- Text.decode(actual, False{})
        return [Text.Field{String.drop(pattern, 1n), decoded}]
    case False{}:
      Text.choose(Result<&2, &2, String, List<&2, Text.Field>>, String.eq(pattern, actual), Done{[]}, Fail{"Not found"})

def capture_segment(+pattern: String, actual: String) -> Result<&2, &2, String, List<&2, Text.Field>>:
  capture_part(String.starts_with(pattern, ":"), pattern, actual)

def capture(pattern: List<&2, String>, path: List<&2, String>) -> Result<&2, &2, String, List<&2, Text.Field>>:
  match pattern path:
    case Nil{} Nil{}: Done{[]}
    case p <> ps s <> ss:
      do Result<&2, &2, String, List<&2, Text.Field>>:
        here : List<&2, Text.Field> <- capture_segment(p, s)
        rest : List<&2, Text.Field> <- capture(ps, ss)
        return List.append(&2, Text.Field, here, rest)
    case _ _: Fail{"Not found"}

def match_path(-A: Data, route: Route<A>, request: Http.Request) -> Result<&2, &2, String, A>:
  Route{method, pattern, decode, encode} = route
  do Result<&2, &2, String, A>:
    params : List<&2, Text.Field> <- capture(String.split(pattern, '/'), String.split(Http.request_path(request), '/'))
    decode(params)

def decode_fields(-A: Data, route: Route<A>, fields: List<&2, Text.Field>) -> Result<&2, &2, String, A>:
  Route{method, pattern, decode, encode} = route
  decode(fields)

def segment_value(value: Maybe<&2, String>) -> Result<&2, &2, String, String>:
  match value:
    case None{}: Fail{"Missing route parameter"}
    case Some{x}: Done{Text.encode(x)}

def segment(pattern: String, fields: List<&2, Text.Field>) -> Result<&2, &2, String, String>:
  match pattern:
    case SCon{':', name}:
      segment_value(Text.lookup(fields, name))
    case _: Done{pattern}

def segments(pattern: List<&2, String>, +fields: List<&2, Text.Field>) -> Result<&2, &2, String, List<&2, String>>:
  match pattern:
    case Nil{}: Done{[]}
    case p <> ps:
      do Result<&2, &2, String, List<&2, String>>:
        s : String <- segment(p, fields)
        rest : List<&2, String> <- segments(ps, fields)
        return s <> rest

def path_to(-A: Data, route: Route<A>, value: A) -> Result<&2, &2, String, String>:
  Route{method, pattern, decode, encode} = route
  do Result<&2, &2, String, String>:
    parts : List<&2, String> <- segments(String.split(pattern, '/'), encode(value))
    return String.join(parts, "/")

def pattern_of(-A: Data, route: Route<A>) -> String:
  Route{method, pattern, decode, encode} = route
  pattern

# Closed templates can be called repeatedly without copying an affine closure.
def handle(~A: Data, ~route: Route<A>, ~handler: A -> Http.Request -> IO(Http.Response), input: Result<&2, &2, String, A>, request: Http.Request) -> IO(Http.Response):
  match input:
    case Fail{message}:
      do IO<Http.Response>:
        return Http.text(404, message)
    case Done{value}:
      do IO<Http.Response>:
        Log.route(pattern_of(A, route))
        handler(value, request)


def method_of(-A: Data, route: Route<A>) -> String:
  Route{method, pattern, decode, encode} = route
  method

def dispatch(~A: Data, ~route: Route<A>, ~handler: A -> Http.Request -> IO(Http.Response), +request: Http.Request) -> IO(Http.Response):
  +expected = method_of(A, route)
  +actual = Http.request_method(request)
  Text.choose(IO(Http.Response), String.eq(actual, expected) || (String.eq(actual, "HEAD") && String.eq(expected, "GET")),
    handle(~A, ~route, ~handler, match_path(A, route, request), request),
    do IO<Http.Response>: return Http.with_header("Allow", expected, Http.text(405, "Method not allowed")))
