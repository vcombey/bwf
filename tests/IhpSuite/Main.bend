import Base
import ./Fixtures.bend as Fixtures
import ./Suite.bend as Suite
import ../Metadata.bend as Db
import ../../scripts/Tooling/Host.bend as Host

def run(args: List<String>) -> IO(Unit):
  match args:
    case prog <> "suite" <> root <> tmp <> Nil{}: Suite.run(prog,root,tmp,False{})
    case prog <> "suite" <> root <> tmp <> "--require-parity" <> Nil{}: Suite.run(prog,root,tmp,True{})
    case _ <> "hold" <> root <> marker <> tool <> Nil{}: Suite.hold(root,marker,tool)
    case _ <> "fixture" <> root <> tmp <> group <> tool <> Nil{}:
      do IO<Unit>:
        dir : String <- Host.canonical_path(tmp)
        url : String <- Host.environment("BWF_FIXTURE_BUILD_URL","")
        runtime : String <- Host.environment("DATABASE_URL","")
        count : Nat <- Fixtures.run(root,dir,group,url,Db.Database{tool,runtime})
        IO.print("RESULT " ++ Nat.show(count) ++ " 0 0")
    case _: IO.die(Unit,1,"Expected the IHP suite or fixture")

def main() -> IO(Unit):
  do IO<Unit>:
    argv : List<String> <- IO.args()
    run(argv)
