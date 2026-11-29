import Base
import ../Tooling/Host.bend as Host
import ../Tooling/JsonFile.bend as JF
import ../Tooling/JsonIO.bend as JsonIO
import ../../libs/json/Json.bend as Json

def request(value: Json.Json) -> IO(Json.Json):
  do IO<Json.Json>:
    encoded : String <- IO.pass(String,JsonIO.scalar_text(Json.render(value)))
    IO.print("BWF-REQUEST " ++ encoded)
    stdin : File <- IO.try(File,File.open("/dev/stdin","r"))
    line : File & Result<&1,&1,U32 & String,String> <- File.read_line(stdin,67108864)
    text : String <- Host.read_contents(line)
    JF.parsed(Json.parse(text))

def required(url: String, error: String) -> IO(String):
  match url:
    case SNil{}: IO.die(String,1,error)
    case _:
      do IO<String>:
        return url

def address(reply: Json.Json) -> IO(String):
  match reply:
    case Json.Arr{Json.Str{url} <> Json.Str{logs} <> Json.Str{error} <> Nil{}}:
      do IO<String>:
        IO.write(logs)
        required(url,error)
    case _: IO.die(String,1,"Invalid compilation database address")

def database() -> IO(String):
  do IO<String>:
    value : Json.Json <- request(Json.Str{"database"})
    address(value)
