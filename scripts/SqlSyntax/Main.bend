import Base
import ./Plan.bend as Plan
import ./Graph.bend as G
import ./Views.bend as Views
import ./Module.bend as Module
import ./Parser.bend as P
import ./Declarations.bend as Declarations
import ../Tooling/Host.bend as Host
import ../Tooling/Syntax.bend as Lex
import ../../libs/json/Json.bend as Json

def emit(parsed: Result<&2, &2, String, String>) -> IO(Unit):
  match parsed:
    case Done{output}: IO.print(output)
    case Fail{message}: IO.die(Unit, 1, message)

def read(path: String,module: Bool) -> IO(Unit):
  do IO<Unit>:
    +source : String <- Host.read(path)
    emit(Json.render(Module.scanned(P.source_scan(source, Lex.Cursor{source, 0n}, []),source,module)))

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "--contains" <> entry <> path <> Nil{}:
      do IO<Unit>:
        nodes : List<&2,G.Node> <- G.walk([entry],[],[])
        IO.print(Lex.select(String,List.contains(~String,~String.eq,Plan.names(nodes),path),_ => "true",_ => "false"))
    case _ <> "--plan" <> root <> entry <> stage <> tmp <> modern <> store <> Nil{}: Plan.run(root,entry,stage,tmp,modern,store)
    case _ <> "--graph" <> entries: Views.graph(entries, False{})
    case _ <> "--views" <> entries: Views.graph(entries, True{})
    case _ <> path <> Nil{}: read(path,False{})
    case _ <> "--functions" <> path <> Nil{}:
      do IO<Unit>:
        source : String <- Host.read(path)
        emit(Json.render(Json.Arr{Declarations.descriptors(Declarations.functions(Lex.Cursor{source, 0n}, []), [])}))
    case _ <> "--record" <> name <> path <> Nil{}:
      do IO<Unit>:
        source : String <- Host.read(path)
        emit(Json.render(Declarations.record(Lex.Cursor{Declarations.mask(Lex.Cursor{source, 0n}), 0n}, name)))
    case _ <> "--module" <> path <> Nil{}: read(path,True{})
    case _: IO.die(Unit, 1, "Expected a Bend file")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
