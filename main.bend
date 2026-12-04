import Base
import ./examples/canonical/main.bend as Journal

def serve(port: U32) -> IO(Unit):
  Journal.serve(port)

def main() -> IO(Unit):
  Journal.main()
