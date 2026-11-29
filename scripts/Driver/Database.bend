import Base
import ../Tooling/Channel.bend as Channel
import ../Tooling/Host.bend as Host
import ../Tooling/JsonFile.bend as JF
import ../Tooling/Syntax.bend as Lex
import ../Tooling/Binary.bend as Binary
import ../../libs/json/Json.bend as Json

type Config is Data:
  Config{supervisor: String, postgres: String, migrations: String, runner: String}

def config(+root: String, migrations: String) -> IO(Config):
  do IO<Config>:
    +supervisor : String <- Binary.path(root,"BuildPostgres")
    pg : String <- Host.run(supervisor,["locate",""])
    runner : String <- Binary.path(root,"Migrate")
    return Config{supervisor,String.trim(pg),migrations,runner}

def spawn(config: Config) -> IO(Channel.Channel):
  Config{supervisor,pg,migrations,runner} = config
  Channel.spawn([supervisor,"session",pg,migrations,runner])

def validated(row: Json.Json) -> IO(String):
  match row:
    case Json.Arr{Json.Str{+url} <> Json.Str{logs} <> Json.Str{error} <> Nil{}}:
      do IO<String>:
        IO.write(logs)
        Lex.select(IO(String),String.is_empty(url),_ => IO.die(String,1,error),_ => IO.pure(String,url))
    case _: IO.die(String,1,"Build database supervisor disconnected")

def connected(reply: Channel.Channel & String) -> IO(Channel.Channel & String):
  (worker,line) = reply
  do IO<Channel.Channel & String>:
    row : Json.Json <- JF.parsed(Json.parse(line))
    url : String <- validated(row)
    return (worker,url)

def address(worker: Channel.Channel) -> IO(Channel.Channel & String):
  do IO<Channel.Channel & String>:
    reply : Channel.Channel & String <- Channel.exchange(worker,"connect")
    connected(reply)

def start(config: Config) -> IO(Channel.Channel & String):
  do IO<Channel.Channel & String>:
    worker : Channel.Channel <- spawn(config)
    address(worker)
