import Base
import ./Project.bend as Project
import ../Tooling/JsonIO.bend as JsonIO
import ./Forms.bend as Forms
import ../../libs/http/Text.bend as Text
import ../Tooling/JsonFile.bend as JF
import ./Imports.bend as Imports
import ../../libs/json/Json.bend as Json

def emit_url(result: Forms.Checked(String)) -> IO(Unit):
  match result:
    case Done{code}: IO.print(Json.quote(code))
    case Fail{message}: IO.die(Unit,1,message)

def url(parts: String & String, form: Json.Json, template: String, browser: Bool) -> IO(Unit):
  (_, query) = parts
  emit_url(Forms.call(Text.choose(Forms.UrlUse,browser,Forms.GetForm{},Forms.GetLink{}),form,template,query))

def url_request(value: Json.Json) -> IO(Unit):
  match value:
    case Json.Arr{form <> Json.Str{+template} <> Json.Boolean{browser} <> Nil{}}:
      url(Text.split_first(template,'?'), form,template,browser)
    case _: IO.die(Unit,1,"Invalid HTML URL template request")

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "--url" <> path <> Nil{}:
      do IO<Unit>:
        request : Json.Json <- JF.read(path)
        url_request(request)
    case _ <> "--views" <> file <> forms <> table <> Nil{}:
      do IO<Unit>:
        input : Json.Json <- JF.read(file)
        routes : Json.Json <- JF.read(forms)
        entities : Json.Json <- JF.read(table)
        output : Json.Json <- Project.lower(Json.Obj{Imports.views(Imports.fields(input),routes)},entities)
        JsonIO.write(output)
    case _: IO.die(Unit,1,"Expected an HTML project or URL request")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
