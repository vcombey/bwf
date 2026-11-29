import Base
import ../libs/json/Json.bend as Json

def expect(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      do IO<Unit>:
        return Unit{}
    case False{}: IO.die(Unit, 1, message)

def parse(result: Result<&2, &2, String, Json.Json>) -> IO(Json.Json):
  match result:
    case Done{value}:
      do IO<Json.Json>:
        return value
    case Fail{error}: IO.die(Json.Json, 1, error)

def string(value: Maybe<&2, Json.Json>) -> IO(String):
  match value:
    case Some{Json.Str{text}}:
      do IO<String>:
        return text
    case _: IO.die(String, 1, "Expected a JSON string")

def command(program: String, args: List<String>, stdin: String) -> IO(U32 & (String & String)):
  IO.try(U32 & (String & String), Process.run(program, args, stdin, 16777216, 420000))

@unsafe
def replace(source: String, +before: String, +after: String) -> String:
  match source:
    case SNil{}: ""
    case SCon{+first, +rest}:
      replace_at(String.starts_with(SCon{first, rest}, before), first, rest, before, after)

def replace_at(found: Bool, first: Char, +rest: String, +before: String, +after: String) -> String:
  match found:
    case True{}: after ++ replace(String.drop(rest, Nat.sub(String.length(before), 1n)), before, after)
    case False{}: SCon{first, replace(rest, before, after)}
