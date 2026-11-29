import Base
import ./Host.bend as Host
import ./JsonIO.bend as JsonIO
import ../../libs/json/Json.bend as Json

def parsed(result: Result<&2,&2,String,Json.Json>) -> IO(Json.Json):
  match result:
    case Fail{error}: IO.die(Json.Json,1,error)
    case Done{value}:
      do IO<Json.Json>:
        return value

def read(path: String) -> IO(Json.Json):
  do IO<Json.Json>:
    text : String <- Host.read(path)
    parsed(Json.parse(text))

def write(path: String, value: Json.Json) -> IO(Unit):
  Host.write(path,JsonIO.encode(value))
