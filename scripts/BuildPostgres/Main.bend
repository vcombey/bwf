import Base
import ./Cluster.bend as Cluster
import ./Owner.bend as Owner
import ./Development.bend as Development
import ./Binaries.bend as Binaries

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "development" <> +data <> socket <> port <> Nil{}:
      do IO<Unit>:
        bin : String <- Binaries.directory(data ++ "/PG_VERSION")
        Development.start(bin,data,socket,port,True{})
    case _ <> "locate" <> version_file <> Nil{}: Binaries.select(version_file)
    case _ <> "start" <> binaries <> data <> socket <> port <> "quiet" <> Nil{}:
      Development.start(binaries, data, socket, port, True{})
    case _ <> "start" <> binaries <> data <> socket <> port <> Nil{}:
      Development.start(binaries, data, socket, port, False{})
    case _ <> "session" <> binaries <> migrations <> runner <> Nil{}: Owner.open(binaries, migrations, runner)
    case _ <> "project-session" <> binaries <> framework <> runner <> Nil{}: Owner.open_project(binaries, framework, runner)
    case _ <> binaries <> Nil{}:
      do IO<Unit>:
        +directory : String <- IO.try(String, Cluster.private_directory())
        ready : Bool <- Cluster.supervise(binaries, directory)
        Cluster.when(Unit, ready, _ => Cluster.announce(directory), _ => Cluster.stop())
    case _: IO.die(Unit, 1, "Expected the PostgreSQL bin directory")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
