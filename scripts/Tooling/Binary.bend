import Base
import ./Host.bend as Host

def path(root: String, name: String) -> IO(String):
  do IO<String>:
    path : String <- Host.run_for(root ++ "/scripts/bend-tool",[name,"--binary"],1200000)
    return String.trim_end(path)
