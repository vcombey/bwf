import Base
import ./Paths.bend as Paths
import ./Syntax.bend as Lex
import ../Dialect/Source.bend as Source
import ../../libs/http/Text.bend as Text

def public_path(name: String) -> String:
  match name:
    case "Text": "libs/http/Text.bend"
    case "Http": "libs/http/Http.bend"
    case "Accept": "libs/http/Accept.bend"
    case "I18n": "src/Bwf/I18n.bend"
    case "Static": "libs/http/Static.bend"
    case "Html": "libs/html/Html.bend"
    case "Alert": "src/Bwf/Alert.bend"
    case "Form": "src/Bwf/Form.bend"
    case "Json": "libs/json/Json.bend"
    case "Sql": "libs/sql/Sql.bend"
    case "Url": "libs/openapi/Url.bend"
    case "AutoRefresh": "src/Bwf/AutoRefresh.bend"
    case "Htmx": "src/Bwf/Htmx.bend"
    case "SwaggerUi": "src/Bwf/SwaggerUi.bend"
    case "Auth": "src/Bwf/Auth.bend"
    case "Contract": "src/Bwf/Contract.bend"
    case "RefreshPolicy": "src/Bwf/RefreshPolicy.bend"
    case "Controller": "src/Bwf/Controller.bend"
    case "Mcp": "src/Bwf/Mcp.bend"
    case "ErrorPage": "src/Bwf/ErrorPage.bend"
    case "Action": "src/Bwf/Action.bend"
    case "Route": "src/Bwf/Route.bend"
    case "Router": "src/Bwf/Router.bend"
    case "Server": "src/Bwf/Server.bend"
    case "StaticSite": "src/Bwf/StaticSite.bend"
    case "Session": "src/Bwf/Session.bend"
    case _: ""

def expand(+line: String, +framework: String, +directory: String, +after: Lex.Cursor) -> String:
  Lex.select(String,String.starts_with(line,"import") && Source.first_is_space(after),_ =>
    +start = Source.scan(after,Lex.Horizontal{})
    +end = Source.path_end(start)
    +specifier = Source.section(start,end)
    +path = Text.choose(String,String.starts_with(specifier,"Bwf."),public_path(String.drop(specifier,4n)),"")
    Lex.select(String,String.is_empty(path),_ => line,_ =>
      String.take(line,Lex.at(start)) ++ Paths.relative(directory,framework ++ "/" ++ path) ++ Lex.text(end)),_ => line)

def lines(xs: List<&2,String>, +framework: String, +directory: String) -> List<&2,String>:
  match xs:
    case Nil{}: []
    case +line <> rest: expand(line,framework,directory,Lex.advance(Lex.Cursor{line,0n},6n)) <> lines(rest,framework,directory)

def source(+raw: String, +framework: String, directory: String) -> String:
  Lex.select(String,String.is_empty(framework) || Bool.not(String.contains(raw,"Bwf.")),_ => raw,_ =>
    String.join(lines(String.lines(raw),framework,directory),"\n"))
