import Base

def SendFailure() -> Type:
  U32 & String

def listen(host: String, port: U32) -> IO(Result<&1, &1, U32 & String, Listener>):
  import "./effs/listen.c"
  import "./effs/listen.js"

def receive(socket: Socket, max_body: U32, timeout_ms: U32) -> IO(Socket & Result<&1, &1, U32 & String, String>):
  import "./effs/receive.c"
  import "./effs/receive.js"
