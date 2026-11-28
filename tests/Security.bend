import Base
import ../src/Bwf/Auth.bend as Auth
import ../src/Bwf/Crypto.bend as Crypto

def check(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS " ++ label)
    case False{}: IO.die(Unit, 1, "FAIL " ++ label)

def verify_hash(+encoded: String) -> IO(Unit):
  do IO<Unit>:
    correct : Bool <- Auth.verify("a sufficiently long password", encoded)
    check(correct, "scrypt verification")
    wrong : Bool <- Auth.verify("wrong password", encoded)
    check(Bool.not(wrong), "scrypt rejects wrong password")

def main() -> IO(Unit):
  do IO<Unit>:
    hash : String <- IO.try(String, Auth.hash("a sufficiently long password"))
    verify_hash(hash)
    equal : Bool <- Crypto.equal("abcdef", "abcdeg")
    check(Bool.not(equal), "constant-time token comparison")
    digest : String <- IO.try(String, Crypto.hmac("key", "The quick brown fox jumps over the lazy dog"))
    check(String.eq(digest, "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8"), "HMAC-SHA256 known vector")
