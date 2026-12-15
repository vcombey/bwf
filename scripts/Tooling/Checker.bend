import Base
import ./Binary.bend as Binary
import ./Host.bend as Host
import ./Syntax.bend as Lex

def installed_arguments(+root: String, native: Bool) -> IO(List<&2,String>):
  +installed = root ++ "/.bwf/toolchains/2.0.41/bin/bend"
  do IO<List<&2,String>>:
    +dialect : String <- Binary.path(root,"Dialect")
    compiler : String <- Lex.select(IO(String),native,_ => do IO<String>: return installed,_ => Host.run(dialect,["bun-base",installed,"2.0.41"]))
    sources : String <- Host.run(dialect,["checker",String.trim_end(compiler),root ++ "/scripts/bend-dev-checker.patch","2.0.41"])
    return [root ++ "/scripts/checker_worker.ts",String.trim_end(sources)]

def arguments(+root: String, native: Bool) -> IO(List<&2,String>):
  do IO<List<&2,String>>:
    +dev : String <- Host.environment("BWF_DEV_BEND","")
    Lex.select(IO(List<&2,String>),String.is_empty(dev),_ => installed_arguments(root,native),_ =>
      do IO<List<&2,String>>:
        return [root ++ "/scripts/checker_worker.ts",Host.parent(Host.parent(dev)) ++ "/bend2"])
