import Base
import ./Codecs.bend as Codecs
import ./Constraints.bend as Constraints
import ./Handlers.bend as Handlers
import ./Urls.bend as Urls

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> root <> scratch <> "codecs" <> samples <> Nil{}: Codecs.run(root, scratch, samples)
    case _ <> root <> scratch <> "handlers" <> Nil{}: Handlers.handlers(root, scratch)
    case _ <> root <> scratch <> "constraints" <> Nil{}: Constraints.check(root, scratch)
    case _ <> root <> scratch <> "urls" <> Nil{}: Urls.check(root,scratch)
    case _: IO.die(Unit, 1, "Expected a project, scratch directory and test name")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
