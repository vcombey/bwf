import Base
import ./Host.bend as Host
import ../../libs/http/Text.bend as Text

def root(framework: String) -> IO(String):
  Host.environment("BWF_PROJECT_ROOT",framework)

def migrations(+framework: String) -> IO(String):
  do IO<String>:
    +project : String <- root(framework)
    +app : String = Text.choose(String,String.eq(project,framework),project ++ "/examples/canonical",project)
    entries : List<&2, String> <- Host.directory_names(app)
    return app ++ Text.choose(String,List.contains(~String,~String.eq,entries,"Migrations"),"/Migrations","/Application/Migrations")
