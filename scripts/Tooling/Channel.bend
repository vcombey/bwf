import Base
import ./Process.bend as Child

type Channel is Type:
  Channel{pid: U32, input: File, output: File}

def opened(pair: U32 & (File & File)) -> Channel:
  (pid, (input, output)) = pair
  Channel{pid, input, output}

def spawn(args: List<String>) -> IO(Channel):
  do IO<Channel>:
    streams : U32 & (File & File) <- IO.try(U32 & (File & File), Child.open_channel(args))
    return opened(streams)

def written(result: File & Result<&1, &1, U32 & String, Unit>, pid: U32, output: File) -> IO(Channel):
  (input, status) = result
  do IO<Channel>:
    IO.pass(Unit, status)
    return Channel{pid,input,output}

def send(worker: Channel, line: String) -> IO(Channel):
  Channel{pid, input, output} = worker
  do IO<Channel>:
    sent : File & Result<&1, &1, U32 & String, Unit> <- File.write(input, line ++ "\n")
    written(sent, pid, output)

def received(result: File & Result<&1, &1, U32 & String, String>, pid: U32, input: File) -> IO(Channel & String):
  (output, status) = result
  do IO<Channel & String>:
    line : String <- IO.pass(String, status)
    return (Channel{pid,input,output}, line)

def read(worker: Channel) -> IO(Channel & String):
  Channel{pid, input, output} = worker
  do IO<Channel & String>:
    result : File & Result<&1, &1, U32 & String, String> <- File.read_line(output,67108864)
    received(result,pid,input)

def exchange(worker: Channel, line: String) -> IO(Channel & String):
  do IO<Channel & String>:
    sent : Channel <- send(worker,line)
    read(sent)

def reap(worker: Channel) -> IO(U32):
  Channel{pid, input, output} = worker
  do IO<U32>:
    File.close(input)
    File.close(output)
    IO.try(U32,Child.wait_child(pid))

def close(worker: Channel) -> IO(Unit):
  do IO<Unit>:
    status : U32 <- reap(worker)
    Child.completed(status)
