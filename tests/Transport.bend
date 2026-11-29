import Base
import ../libs/http/Transport.bend as Transport

def main() -> IO(Unit):
  do IO<Unit>:
    listener : Listener <- IO.try(Listener, Transport.listen("127.0.0.1", 0))
    Listener.close(listener)
