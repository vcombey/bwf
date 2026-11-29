import Base
import ./Host.bend as Host
import ../../libs/http/Text.bend as Text

def root(framework: String) -> IO(String):
  Host.environment("BWF_PROJECT_ROOT",framework)

def migrations(+framework: String) -> IO(String):
  do IO<String>:
    +app : String <- root(framework)
    return Text.choose(String,String.eq(app,framework),app ++ "/examples/canonical",app) ++ "/Application/Migrations"
