import Base
import ../main.bend as Journal
import ./JournalRefresh.bend as JournalRefresh
import bend-web-framework@0.1.2.0/Url.bend as Url

def run(value: Result<&2, &2, String, U32>) -> IO(Unit):
  match value:
    case Done{port}: Journal.serve(port)
    case Fail{message}: IO.die(Unit, 1, message)

def main() -> IO(Unit):
  do IO<Unit>:
    JournalRefresh.run()
    value : String <- IO.try(String, IO.get_env("BWF_TEST_PORT"))
    run(Url.parse_u32(value))
