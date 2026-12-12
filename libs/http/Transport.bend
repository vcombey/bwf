import Base

def SendFailure() -> Type:
  U32 & String

def listen(host: String, port: U32) -> IO(Result<&1, &1, U32 & String, Listener>):
  TCP.listen(host, port)

# Method, target, header pairs and body. An empty method indicates EOF or
# an idle timeout before the first byte.
def Parts() -> Type:
  String & (String & (List<&1, String & String> & String))

def receive(socket: Socket, max_body: U32, timeout_ms: U32) -> IO(Socket & Result<&1, &1, U32 & String, Parts>):
  import "./effs/receive.c"
  import "./effs/receive.js"
