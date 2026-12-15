import Base
import ../HtmlSyntax/Parser.bend as H
import ../SqlSyntax/Parser.bend as S
import ../SqlSyntax/Module.bend as M
import ../Tooling/Syntax.bend as Lex
import ../Tooling/Host.bend as Host
import ../Tooling/JsonIO.bend as JsonIO
import ../../libs/json/Json.bend as Json

def number(n: Nat) -> Json.Json:
  Json.Number{Nat.show(n)}

# All offsets count Unicode characters, including the masked SQL regions.
def nodes(items: List<&2, H.Node>) -> List<&2, Json.Json>:
  match items:
    case Nil{}: []
    case H.Tag{name, start, opening, end, _, attrs, children} <> rest:
      Json.Arr{[Json.Str{name}, number(start), number(opening), number(end),
        Json.Arr{nodes(attrs)}, Json.Arr{nodes(children)}]} <> nodes(rest)
    case H.Attribute{name, value} <> rest:
      Json.Arr{[Json.Str{name}, Json.Arr{nodes(value)}]} <> nodes(rest)
    case H.Static{start, end} <> rest:
      Json.Arr{[number(start), number(end)]} <> nodes(rest)
    case H.Hole{start, end, explicit, _} <> rest:
      Json.Arr{[number(Nat.sub(start, Lex.select(Nat, explicit, _ => 2n, _ => 1n))), number(end)]} <> nodes(rest)
    case H.Raw{_, _} <> rest: nodes(rest)

def html(parsed: H.Parsed, queries: Json.Json) -> IO(Unit):
  match parsed:
    case H.Invalid{at, message}: IO.die(Unit, 1, message ++ " at character " ++ Nat.show(at))
    case H.Parsed{items, _}: JsonIO.write(Json.Arr{[Json.Arr{nodes(items)}, queries]})

def masked_html(result: M.Scan, queries: Json.Json) -> IO(Unit):
  match result:
    case M.Scan{masked, _}:
      html(H.parse(H.BendCode{0n, 0n, True{}, False{}}, Lex.Cursor{masked, 0n}), queries)

def scan(result: S.Queries, source: String) -> IO(Unit):
  match result:
    case S.Failure{at, message}: IO.die(Unit, 1, message ++ " at character " ++ Nat.show(at))
    case S.Queries{+blocks}:
      masked_html(M.masked(blocks, source, 0n, [], []), Json.Arr{S.json_queries(blocks)})

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> path <> Nil{}:
      do IO<Unit>:
        +source : String <- Host.read(path)
        scan(S.source_scan(source, Lex.Cursor{source, 0n}, []), source)
    case _: IO.die(Unit, 1, "Expected a Bend file")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
