import Base
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Session.bend as Session

def session_row(id: String) -> Sql.Outcome(Maybe<&2, Session.Session>):
  Session.loaded(Done{[[Some{"session"}, Some{"csrf"}, Some{id}]]})

def checked(raw: String, id: Sql.Outcome(Sql.Id<"users">), session: Sql.Outcome(Maybe<&2, Session.Session>)) -> Bool:
  match id session:
    case Done{value} Done{Some{Session.Session{_, _, Some{stored}}}}:
      +text = Sql.id_value("users", value)
      String.eq(raw, text) && String.eq(text, Sql.id_value("users", stored))
    case _ _: False{}

def roundtrip(+count: Nat) -> Bool:
  match count:
    case 0n: True{}
    case 1n+n:
      +digits = Nat.show(count)
      +raw = "12345678-9aBC-def0-0000-" ++ String.repeat("0", Nat.sub(12n, String.length(digits))) ++ digits
      checked(raw, Sql.make_id("users", raw), session_row(raw)) && roundtrip(n)

def rejects(id: Sql.Outcome(Sql.Id<"users">), session: Sql.Outcome(Maybe<&2, Session.Session>)) -> Bool:
  match id session:
    case Fail{_} Fail{_}: True{}
    case _ _: False{}

def invalid(values: List<&2, String>) -> Bool:
  match values:
    case Nil{}: True{}
    case +raw <> rest: rejects(Sql.id_cell("users", Some{raw}), session_row(raw)) && invalid(rest)

def expect(ok: Bool, label: String) -> IO(Unit):
  match ok:
    case True{}: IO.print("PASS " ++ label)
    case False{}: IO.die(Unit, 1, label)

def run() -> IO(Unit):
  do IO<Unit>:
    expect(roundtrip(128n), "UUID keys round-trip through SQL and session loading")
    expect(invalid(["", "bad", "000000000000000000000000000000000000", "00000000-0000-0000-0000-00000000000z",
      "00000000-0000-0000-0000-0000000000000"]), "Malformed UUIDs cannot enter a typed session")
