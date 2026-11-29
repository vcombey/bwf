import Base

def subscribe(socket: Socket, database: String) -> IO(Socket):
  import "./effs/subscribe.c"
  import "./effs/subscribe.js"

def serve(database: String, socket: Socket) -> IO(Unit):
  do IO<Unit>:
    subscribed : Socket <- subscribe(socket, database)
    Socket.close(subscribed)
