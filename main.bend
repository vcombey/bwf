import Base
import ./examples/canonical/Web/Controller.bend as Controller
import ./src/Bwf/Server.bend as Server

def main() -> IO(Unit):
  Server.serve(~Controller.app, "127.0.0.1", 18088)
