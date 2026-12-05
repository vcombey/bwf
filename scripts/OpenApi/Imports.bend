import Base
import ../Tooling/Document.bend as Doc
import ../Tooling/Paths.bend as Paths
import ../../libs/json/Json.bend as Json

def libraries(+root: String) -> Doc.Fields:
  [("Text",Json.Str{root ++ "/libs/http/Text.bend"}),("Url",Json.Str{root ++ "/libs/openapi/Url.bend"}),
   ("Route",Json.Str{root ++ "/src/Bwf/Route.bend"}),("Contract",Json.Str{root ++ "/src/Bwf/Contract.bend"}),
   ("Controller",Json.Str{root ++ "/src/Bwf/Controller.bend"}),("Router",Json.Str{root ++ "/src/Bwf/Router.bend"}),
   ("Mcp",Json.Str{root ++ "/src/Bwf/Mcp.bend"}),
   ("Form",Json.Str{root ++ "/src/Bwf/Form.bend"}),
   ("Action",Json.Str{root ++ "/src/Bwf/Action.bend"}),("ErrorPage",Json.Str{root ++ "/src/Bwf/ErrorPage.bend"}),("Sql",Json.Str{root ++ "/libs/sql/Sql.bend"}),
   ("Http",Json.Str{root ++ "/libs/http/Http.bend"}),("Html",Json.Str{root ++ "/libs/html/Html.bend"}),("Json",Json.Str{root ++ "/libs/json/Json.bend"})]

def relative(xs: Doc.Fields, +dir: String) -> Doc.Fields:
  match xs:
    case (alias,Json.Str{path}) <> rest: (alias,Json.Str{Paths.relative(dir,path)}) <> relative(rest,dir)
    case _: []

def named(xs: Doc.Fields) -> Doc.Fields:
  match xs:
    case Nil{}: []
    case (+alias,_) <> rest: (alias,Json.Str{"Bwf." ++ alias}) <> named(rest)
