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
    return Config{supervisor,String.trim(pg),migrations,root ++ "/scripts/bwf-migrate"}

def spawn_session(config: Config, mode: String) -> IO(Channel.Channel):
  Config{supervisor,pg,migrations,runner} = config
  Channel.spawn([supervisor,mode,pg,migrations,runner])

def spawn(config: Config) -> IO(Channel.Channel):
  spawn_session(config,"session")

def spawn_project(+root: String) -> IO(Channel.Channel):
  do IO<Channel.Channel>:
    owner : Config <- config(root,root)
    spawn_session(owner,"project-session")

def validated(row: Json.Json) -> IO(String):
  match row:
    case Json.Arr{Json.Str{+url} <> Json.Str{+logs} <> Json.Str{error} <> Nil{}}:
      do IO<String>:
        # Keep the program's stdout intact when bwf test starts a build database.
        Lex.select(IO(Unit),String.is_empty(logs),_ => do IO<Unit>: return Unit{},_ => IO.print_err(String.trim_end(logs)))
        Lex.select(IO(String),String.is_empty(url),_ => IO.die(String,1,error),_ => do IO<String>: return url)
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
