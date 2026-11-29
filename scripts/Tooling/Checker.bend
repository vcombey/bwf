import Base
import ./Binary.bend as Binary
import ./Host.bend as Host
import ./Syntax.bend as Lex

def arguments(+root: String, native: Bool) -> IO(List<&2,String>):
  +installed = root ++ "/.bwf/toolchains/2.0.40/bin/bend"
  do IO<List<&2,String>>:
    +dialect : String <- Binary.path(root,"Dialect")
    compiler : String <- Lex.select(IO(String),native,_ => do IO<String>: return installed,_ => Host.run(dialect,["bun-base",installed,"2.0.40"]))
    sources : String <- Host.run(dialect,["checker",String.trim_end(compiler),root ++ "/scripts/bend-dev-checker.patch","2.0.40"])
    return [root ++ "/scripts/checker_worker.ts",String.trim_end(sources)]
