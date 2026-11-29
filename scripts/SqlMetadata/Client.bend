import Base
import ../Tooling/Channel.bend as Channel
import ../Tooling/Document.bend as Doc
import ../../libs/json/Json.bend as Json

def Answer() -> Type:
  Result<&2, &2, String, Json.Json>

def unpack(value: Maybe<&2, Json.Json>, error: String) -> Answer:
  match value:
    case Some{v}: Done{v}
    case _: Fail{error}

def result(parsed: Answer) -> Answer:
  match parsed:
    case Fail{e}: Fail{e}
    case Done{+obj}:
      unpack(Json.field(obj,"ok"), Doc.text(Doc.get(obj,"error")))

def answer(read: Channel.Channel & String) -> Channel.Channel & Answer:
  (worker, line) = read
  (worker,result(Json.parse(line)))

def encoded(value: Result<&2, &2, String, String>) -> Result<&1, &1, U32 & String, String>:
  match value:
    case Done{text}: Done{text}
    case Fail{err}: Fail{(1,err)}

def request(worker: Channel.Channel, args: List<&2, Json.Json>) -> IO(Channel.Channel & Answer):
  do IO<Channel.Channel & Answer>:
    payload : String <- IO.pass(String, encoded(Json.render(Json.Arr{args})))
    response : Channel.Channel & String <- Channel.exchange(worker,payload)
    return answer(response)

def accepted(reply: Answer, worker: Channel.Channel) -> IO(Channel.Channel):
  match reply:
    case Done{_}:
      do IO<Channel.Channel>:
        return worker
    case Fail{error}:
      do IO<Channel.Channel>:
        Channel.close(worker)
        IO.die(Channel.Channel,1,error)

def connected(read: Channel.Channel & String) -> IO(Channel.Channel):
  (worker, line) = read
  accepted(result(Json.parse(line)),worker)

def open(tool: String, url: String) -> IO(Channel.Channel):
  do IO<Channel.Channel>:
    worker : Channel.Channel <- Channel.spawn(["env","DATABASE_URL=" ++ url,tool])
    response : Channel.Channel & String <- Channel.read(worker)
    connected(response)

type Session<-A: Type> is Type:
  Session{action: Channel.Channel -> IO(Channel.Channel & A)}

def Session.run(-A: Type, session: Session<A>, worker: Channel.Channel) -> IO(Channel.Channel & A):
  Session{action} = session
  action(worker)

def Session.pure(-A: Type, value: A) -> Session<A>:
  Session{worker => do IO<Channel.Channel & A>: return (worker,value)}

def Session.next(-A: Type, -B: Type, reply: Channel.Channel & A, next: A -> Session<B>) -> IO(Channel.Channel & B):
  (worker,value) = reply
  Session.run(B,next(value),worker)

def Session.bind(-A: Type, -B: Type, action: Session<A>, next: A -> Session<B>) -> Session<B>:
  Session{worker =>
    do IO<Channel.Channel & B>:
      reply : Channel.Channel & A <- Session.run(A,action,worker)
      Session.next(A,B,reply,next)}

def checked(response: Channel.Channel & Answer) -> IO(Channel.Channel & Json.Json):
  match response:
    case (worker,Done{value}):
      do IO<Channel.Channel & Json.Json>:
        return (worker,value)
    case (worker,Fail{error}):
      do IO<Channel.Channel & Json.Json>:
        Channel.close(worker)
        IO.die(Channel.Channel & Json.Json,1,error)

def ask(args: List<&2, Json.Json>) -> Session<Json.Json>:
  Session{worker =>
    do IO<Channel.Channel & Json.Json>:
      response : Channel.Channel & Answer <- request(worker,args)
      checked(response)}

def lift(-A: Type, action: IO(A)) -> Session<A>:
  Session{worker =>
    do IO<Channel.Channel & A>:
      v : A <- action
      return (worker,v)}
