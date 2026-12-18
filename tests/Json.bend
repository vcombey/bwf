import Base
import ../libs/json/Json.bend as Json

def check(ok: Bool, name: String) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS " ++ name)
    case False{}: IO.die(Unit, 1, "FAIL " ++ name)

def rendered(result: Result<&2, &2, String, Json.Json>) -> Result<&2, &2, String, String>:
  match result:
    case Done{x}: Json.render(x)
    case Fail{e}: Fail{e}

def equal(result: Result<&2, &2, String, String>, expected: String) -> Bool:
  match result:
    case Done{x}: String.eq(x, expected)
    case Fail{e}: False{}

def invalid(result: Result<&2, &2, String, Json.Json>) -> Bool:
  match result:
    case Fail{e}: True{}
    case Done{x}: False{}

def string_value(result: Result<&2, &2, String, Json.Json>, expected: String) -> Bool:
  match result:
    case Done{Json.Str{value}}: String.eq(value, expected)
    case _: False{}

def rejected(result: Result<&2, &2, String, String>) -> Bool:
  match result:
    case Fail{_}: True{}
    case _: False{}

def main() -> IO(Unit):
  do IO<Unit>:
    check(equal(rendered(Json.parse(" {\"x\": [1,-2.5e+3,null,true,false,\"é\"]} ")), "{\"x\":[1,-2.5e+3,null,true,false,\"é\"]}"), "nested JSON roundtrip")
    check(equal(rendered(Json.parse("\"\\uD83D\\uDE00\"")), "\"😀\""), "JSON surrogate pair")
    +large : String = String.repeat("module source ", 128n)
    check(string_value(Json.parse("\"" ++ large ++ "\""), large), "long JSON source string")
    check(rejected(Json.render(Json.Obj{[("n", Json.Arr{[Json.Number{"1e"}]})]})), "reject invalid nested JSON numbers on output")
    check(rejected(Json.render(Json.Number{"1,2"})), "reject multiple values in one number")
    check(invalid(Json.parse("[1,]")), "reject trailing comma")
    check(invalid(Json.parse("[01]")), "reject leading zero")
    check(invalid(Json.parse("[1e]")), "reject incomplete exponent")
    check(invalid(Json.parse("{\"a\" 1}")), "reject missing colon")
    check(invalid(Json.parse("true false")), "reject trailing tokens")
    check(invalid(Json.parse("\"\\uD800x\"")), "reject unpaired surrogate")
    check(invalid(Json.parse("\"\\x\"")), "reject unknown escape")
