import Base
import ../../scripts/Tooling/Host.bend as Host
import ../../libs/http/Text.bend as Text

def Bytes() -> Data:
  List<&2, U32>

def bytes(text: String) -> Bytes:
  match text:
    case SNil{}: []
    case SCon{c, rest}: Char.to_u32(c) <> bytes(rest)

def equal(left: Bytes, right: Bytes) -> Bool:
  match left right:
    case Nil{} Nil{}: True{}
    case a <> tail b <> rest: U32.is_eq(a, b) && equal(tail, rest)
    case _ _: False{}

def assert(ok: Bool, message: String) -> IO(Unit):
  match ok:
    case True{}:
      do IO<Unit>:
        return Unit{}
    case False{}: IO.die(Unit, 1, message)

def byte_range(size: Nat, +start: U32) -> Bytes:
  match size:
    case 0n: []
    case 1n+n: start <> byte_range(n, U32.add(start, 1))

def payload() -> Bytes:
  List.append(&2, U32, [137, 80, 78, 71, 13, 10, 26, 10],
    List.concat(&2, U32, List.replicate(Bytes, 300n, byte_range(256n, 0))))

def close_file(pair: File & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (file, result) = pair
  do IO<Unit>:
    File.close(file)
    IO.pass(Unit, result)

def write_fixture(path: String) -> IO(Unit):
  do IO<Unit>:
    file : File <- IO.try(File, File.open(path, "w"))
    saved : File & Result<&1, &1, U32 & String, Unit> <- File.write_bytes(file, payload())
    close_file(saved)

def fixtures(+root: String) -> IO(Unit):
  +directory = root ++ "/static"
  do IO<Unit>:
    Host.command("mkdir", ["-p", "--", directory ++ "/images"])
    write_fixture(directory ++ "/images/café.png")
    Host.write(directory ++ "/.hidden", "private")
    Host.write(root ++ "/private.txt", "private")
    Host.command("ln", ["-s", "--", root ++ "/private.txt", directory ++ "/link.txt"])
    Host.command("ln", ["-s", "--", root, directory ++ "/linked"])

def Sent() -> Type:
  Poll<&1, &1, Result<&1, &1, (U32 & String) & Bytes, Unit>, Bytes>

def after_send(sent: Socket & Sent) -> IO(Socket):
  match sent:
    case (socket, Ready{Done{_}}):
      do IO<Socket>:
        return socket
    case (socket, _):
      do IO<Socket>:
        Socket.close(socket)
        IO.die(Socket, 1, "Could not send the HTTP test request")

def send(parts: List<&2, Bytes>, socket: Socket) -> IO(Socket):
  match parts:
    case Nil{}:
      do IO<Socket>:
        return socket
    case part <> rest:
      do IO<Socket>:
        result : Socket & Sent <- TCP.try_send_bytes(socket, part, 3000)
        updated : Socket <- after_send(result)
        IO.sleep(5)
        send(rest, updated)

def Received() -> Type:
  Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, Bytes>>, Unit>

def receive_chunk(result: Socket & Received, accumulated: List<&2, Bytes>,
                  next: Socket -> List<&2, Bytes> -> IO(Bytes)) -> IO(Bytes):
  match result:
    case (socket, Ready{Done{Some{part}}}): next(socket, part <> accumulated)
    case (socket, Ready{Done{None{}}}):
      do IO<Bytes>:
        Socket.close(socket)
        return List.concat(&2, U32, List.reverse(&2, Bytes, accumulated))
    case (socket, _):
      do IO<Bytes>:
        Socket.close(socket)
        IO.die(Bytes, 1, "Could not read the HTTP test response")

@unsafe
def receive(socket: Socket, accumulated: List<&2, Bytes>) -> IO(Bytes):
  do IO<Bytes>:
    result : Socket & Received <- TCP.try_recv_bytes(socket, 65536, 3000)
    receive_chunk(result, accumulated, next => chunks => receive(next, chunks))

def exchange(parts: List<&2, Bytes>) -> IO(Bytes):
  do IO<Bytes>:
    socket : Socket <- IO.try(Socket, TCP.connect("127.0.0.1", 18087))
    ready : Socket <- send(parts, socket)
    receive(ready, [])

def persistent(method: String, path: String, headers: String) -> Bytes:
  bytes(method ++ " " ++ path ++ " HTTP/1.1\r\nHost: localhost\r\n" ++ headers ++ "\r\n")

def packet(method: String, path: String, headers: String) -> Bytes:
  persistent(method, path, headers ++ "Connection: close\r\n")

type Response is Data:
  Response{headers: String, body: Bytes}

def split_response(input: Bytes, reversed: String) -> Result<&1, &1, U32 & String, Response>:
  match input:
    case 13 <> 10 <> 13 <> 10 <> body: Done{Response{String.reverse(reversed), body}}
    case c <> rest: split_response(rest, SCon{Chr{c}, reversed})
    case Nil{}: Fail{(1, "HTTP response lacked a header boundary")}

def request(parts: List<&2, Bytes>) -> IO(Response):
  do IO<Response>:
    input : Bytes <- exchange(parts)
    IO.pass(Response, split_response(input, ""))

def status(headers: String, code: U32) -> Bool:
  String.starts_with(headers, "HTTP/1.1 " ++ U32.show(code) ++ " ")

def binary_response(response: Response) -> IO(Unit):
  match response:
    case Response{+headers, body}:
      assert(status(headers, 200) && String.contains(headers, "Content-Type: image/png") && equal(body, payload()),
        "Unexpected binary asset response")

def head_response(response: Response, length: String) -> IO(Unit):
  match response:
    case Response{+headers, body}:
      assert(status(headers, 200) && String.contains(headers, "Content-Length: " ++ length) &&
        List.is_empty(&2, U32, body), "Unexpected HEAD response")

def method_response(response: Response) -> IO(Unit):
  match response:
    case Response{+headers, _}:
      assert(status(headers, 405) && String.contains(headers, "Allow: GET, HEAD"),
        "Static resource accepted an unsupported method")

def absent(response: Response, path: String) -> IO(Unit):
  match response:
    case Response{headers, body}:
      assert(status(headers, 404) && List.is_empty(&2, U32, body), "Unexpected response to " ++ path)

def missing_assets(paths: List<&2, String>) -> IO(Unit):
  match paths:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case +path <> rest:
      do IO<Unit>:
        response : Response <- request([packet("GET", path, "")])
        absent(response, path)
        missing_assets(rest)

def check_static() -> IO(Unit):
  do IO<Unit>:
    binary : Response <- request([packet("GET", "/static/images/caf%C3%A9.png?v=1", "")])
    binary_response(binary)
    head : Response <- request([packet("HEAD", "/static/images/caf%C3%A9.png", "")])
    head_response(head, "76808")
    method : Response <- request([packet("POST", "/static/images/caf%C3%A9.png", "")])
    method_response(method)
    missing_assets(["/static/missing.png", "/static", "/static/images/", "/static/.hidden",
      "/static/%2e%2e/private.txt", "/static/link.txt", "/static/linked/private.txt"])
    IO.print("PASS static HTTP: binary bytes, MIME, HEAD, missing files and directory confinement")

def assert_status(response: Response, +code: U32) -> IO(Unit):
  match response:
    case Response{headers, _}: assert(status(headers, code), "Expected HTTP status " ++ U32.show(code))

def basic_response(response: Response) -> IO(Unit):
  match response:
    case Response{headers, body}:
      assert(status(headers, 200) && equal(body,
        List.append(&2, U32, bytes("Bonjour "), [195, 169, 240, 159, 152, 128])), "Unexpected UTF-8 response")

def check_pair(pair: Response) -> IO(Unit):
  Response{+first, rest} = pair
  do IO<Unit>:
    assert(status(first, 200) && String.contains(first, "Content-Length: 14") &&
      Bool.not(String.contains(first, "Connection: close")), "HEAD closed a persistent connection")
    second : Response <- IO.pass(Response, split_response(rest, ""))
    basic_response(second)

def check_body_boundary(pair: Response) -> IO(Unit):
  Response{headers, +rest} = pair
  do IO<Unit>:
    basic_response(Response{headers, List.take(&2, U32, rest, 14n)})
    second : Response <- IO.pass(Response, split_response(List.drop(&2, U32, rest, 14n), ""))
    head_response(second, "14")

def check_persistence() -> IO(Unit):
  +first = persistent("HEAD", "/", "")
  +last = persistent("GET", "/", "Connection: keep-alive\r\nConnection: other, ClOsE\r\n")
  do IO<Unit>:
    pipelined : Response <- request([List.append(&2, U32, first, last)])
    check_pair(pipelined)
    delayed : Response <- request([first, last])
    check_pair(delayed)
    post : Bytes = persistent("POST", "/", "Content-Length: 4\r\n")
    pair : Response <- request([post, [240, 159], 152 <> 128 <> packet("HEAD", "/", "")])
    check_body_boundary(pair)
    IO.print("PASS HTTP: persistent connections, pipelined requests, body boundary and close tokens")

def reject(headers: String, expected: U32) -> IO(Unit):
  do IO<Unit>:
    response : Response <- request([packet("POST", "/", headers)])
    assert_status(response, expected)

def check_echo(response: Response, +method: String) -> IO(Unit):
  Response{headers, body} = response
  assert(status(headers, 201) && equal(body, bytes(method ++ "|a b|yes|data")),
    "HTTP request fields changed for " ++ method)

def check_method(+method: String) -> IO(Unit):
  do IO<Unit>:
    response : Response <- request([packet(method, "/echo?q=a%20b", "x-TeSt:  yes \t\r\nContent-Length: 4\r\n"), bytes("data")])
    check_echo(response, method)

def check_methods() -> IO(Unit):
  do IO<Unit>:
    check_method("QUERY")
    check_method("REPORT")
    check_method("BWFTEST")
    check_method("Find-Item")
    check_method("X")
    check_method("DESCRIBE")
    invalid : Response <- request([packet("bad(", "/", "")])
    assert_status(invalid, 400)
    malformed : Response <- request([packet("Find-Item", "/", "Content-Length: nope\r\n")])
    assert_status(malformed, 400)
    IO.print("PASS HTTP: extension methods, case, query, header and body")

def check_framing() -> IO(Unit):
  do IO<Unit>:
    response : Response <- request([packet("GET", "/", "")])
    basic_response(response)
    head : Response <- request([packet("HEAD", "/", "")])
    head_response(head, "14")
    reject("Content-Length: 1\r\nContent-Length: 1\r\n", 400)
    reject("Host: second\r\n", 400)
    reject("Transfer-Encoding: chunked\r\n", 400)
    reject("X-Test: value\nContent-Length: 1\r\n", 400)
    reject("Content-Length: -1\r\n", 400)
    reject("Content-Length: 99999999999999999999999\r\n", 413)
    fragmented : Response <- request([
      List.append(&2, U32, packet("POST", "/", "Content-Length: 4\r\n"), [240]), [159, 152], [128]])
    assert_status(fragmented, 200)
    invalid : Response <- request([
      List.append(&2, U32, packet("POST", "/", "Content-Length: 2\r\n"), [192, 175])])
    assert_status(invalid, 400)

def check_header_limit() -> IO(Unit):
  +prefix : String = "GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\nX-Test: "
  +value = String.repeat("x", Nat.sub(16384n, String.length(prefix ++ "\r\n\r\n")))
  do IO<Unit>:
    allowed : Response <- request([bytes(prefix ++ value ++ "\r\n\r\n")])
    basic_response(allowed)
    large : Response <- request([bytes(prefix ++ value ++ "x\r\n\r\n")])
    assert_status(large, 431)

def healthy(response: Response) -> Bool:
  match response:
    case Response{headers, _}: status(headers, 200)

def client() -> IO(Bool):
  do IO<Bool>:
    response : Response <- request([packet("GET", "/", "")])
    return healthy(response)

def join_clients(clients: List<&2, Chan(Bool)>) -> IO(Unit):
  match clients:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case handle <> rest:
      do IO<Unit>:
        ok : Bool <- IO.join(Bool, handle)
        assert(ok, "Concurrent HTTP client failed")
        join_clients(rest)

def parallel_clients(count: Nat, clients: List<&2, Chan(Bool)>) -> IO(Unit):
  match count:
    case 0n: join_clients(clients)
    case 1n+n:
      do IO<Unit>:
        handle : Chan(Bool) <- IO.fork(Bool, client())
        parallel_clients(n, handle <> clients)

def verify() -> IO(Unit):
  do IO<Unit>:
    check_static()
    check_framing()
    check_methods()
    check_persistence()
    parallel_clients(8n, [])
    parallel_clients(8n, [])
    parallel_clients(8n, [])
    check_header_limit()
    IO.print("PASS HTTP: GET, HEAD, framing, limits, fragmented UTF-8, 24 concurrent clients")

def ready(read: Bool, file: String) -> IO(Bool):
  match read:
    case False{}:
      do IO<Bool>:
        return False{}
    case True{}:
      do IO<Bool>:
        log : String <- Host.read(file)
        return String.contains(log, "server.listening")

def await_ready(attempt: Nat, +file: String) -> IO(Unit):
  match attempt:
    case 0n: IO.die(Unit, 1, "The HTTP test server did not announce readiness")
    case 1n+n:
      do IO<Unit>:
        exists : Bool <- Host.is_file(file)
        up : Bool <- ready(exists, file)
        IO.sleep(20)
        Text.choose(IO(Unit), up, verify(), await_ready(n, file))

def run(args: List<String>) -> IO(Unit):
  match args:
    case _ <> "fixtures" <> root <> Nil{}: fixtures(root)
    case _ <> "verify" <> log <> Nil{}: await_ready(500n, log)
    case _: IO.die(Unit, 1, "Expected fixtures DIRECTORY or verify LOG")

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    run(args)
