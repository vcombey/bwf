import Base
import ../Probe.bend as Probe
import ../../scripts/Tooling/Host.bend as Host
import ../../libs/json/Json.bend as Json

type Expected is Data:
  Output{text: String}
  Error{message: String}
  Contains{text: String}

def match_result(expected: Expected, +status: U32, +out: String, +errors: String) -> IO(Unit):
  match expected:
    case Error{+part}: Probe.expect(Bool.not(U32.is_eq(status, 0)) && String.contains(out ++ errors, part),
      "Expected failure containing " ++ part ++ " (exit " ++ U32.show(status) ++ "): " ++ out ++ errors)
    case Output{+wanted}: Probe.expect(U32.is_eq(status, 0) && String.eq(out, Json.quote(wanted)), "Unexpected output: " ++ out ++ errors)
    case Contains{+part}: Probe.expect(U32.is_eq(status, 0) && String.contains(Result.default(&2,&2,String,String, Json.string(Result.default(&2,&2,String,Json.Json,Json.parse(out),Json.Null{})), out), part), "Missing " ++ part ++ " in " ++ out ++ errors)

def evaluate(expected: Expected, +status: U32, streams: String & String) -> IO(Unit):
  (out, errors) = streams
  match_result(expected, status, String.trim(out), errors)

def checked(expected: Expected, result: U32 & (String & String)) -> IO(Unit):
  (code, streams) = result
  evaluate(expected, code, streams)

def compile(driver: String, +entry: String, source: String, expected: Expected) -> IO(Unit):
  do IO<Unit>:
    Host.write(entry, source)
    result : U32 & (String & String) <- Probe.command(driver, ["test", "--entry", entry], "")
    checked(expected, result)

type Edit is Data:
  Edit{before: String, after: String, expected: Expected}

def edits(+driver: String, +entry: String, +source: String, cases: List<&2, Edit>) -> IO(Unit):
  match cases:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case Edit{+before, after, expected} <> rest:
      do IO<Unit>:
        Probe.expect(String.contains(source, before), "Missing fixture text " ++ before)
        compile(driver, entry, Probe.replace(source, before, after), expected)
        edits(driver, entry, source, rest)
