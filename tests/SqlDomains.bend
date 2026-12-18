import Base
import bend-web-framework@0.1.2.0/Json.bend as Json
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

def accepted(-A: Data, result: Sql.Outcome(A)) -> Bool:
  match result:
    case Done{_}: True{}
    case _: False{}

def same(x: Bool, +y: Bool) -> Bool:
  match x:
    case True{}: y
    case False{}: Bool.not(y)

def temporal(value: String, date: Bool, local: Bool, zoned: Bool) -> Bool:
  +text = value
  same(accepted(Sql.Date, Sql.date_cell(Some{text})), date) &&
    same(accepted(Sql.LocalTimestamp, Sql.local_timestamp_cell(Some{text})), local) &&
    same(accepted(Sql.Timestamp, Sql.timestamp_cell(Some{text})), zoned)

def run() -> IO(Unit):
  do IO<Unit>:
    expect(Bool.not(accepted(Maybe<&2, Session.Session>, Session.from_row("a; b", "csrf", None{}))) &&
      Bool.not(accepted(Maybe<&2, Session.Session>, Session.from_row("session", "", None{}))), "Reject invalid stored session tokens")
    expect(roundtrip(128n), "UUID keys round-trip through SQL and session loading")
    expect(invalid(["", "bad", "000000000000000000000000000000000000", "00000000-0000-0000-0000-00000000000z",
      "00000000-0000-0000-0000-0000000000000"]), "Malformed UUIDs cannot enter a typed session")
    expect(temporal("2024-02-29", True{}, False{}, False{}) &&
      temporal("2023-02-29", False{}, False{}, False{}) &&
      temporal("2024-02-29 12:23:34.1234", False{}, True{}, False{}) &&
      temporal("2024-02-29 12:23:34.1234+00", False{}, False{}, True{}) &&
      temporal("2024-02-29T12:23:34-04:00", False{}, False{}, True{}) &&
      temporal("infinity", True{}, True{}, True{}), "Separate dates, timestamps and zoned timestamps")
    expect(accepted(Sql.Integer, Sql.int2_cell(Some{"32767"})) &&
      Bool.not(accepted(Sql.Integer, Sql.int2_cell(Some{"32768"}))) &&
      Bool.not(accepted(Sql.Integer, Sql.int4_cell(Some{"-2147483649"}))) &&
      Bool.not(accepted(Sql.Integer, Sql.integer_cell(Some{"9223372036854775808"}))) &&
      Bool.not(accepted(Sql.Decimal, Sql.decimal_cell(Some{"12e"}))) &&
      accepted(Sql.Decimal, Sql.decimal_cell(Some{"-0.123400"})), "Check SQL integer widths and decimal grammar")
    expect(accepted(Sql.Bytes, Sql.bytes_cell(Some{"\\x00aa"})) &&
      Bool.not(accepted(Sql.Bytes, Sql.bytes_cell(Some{"\\x0"}))) &&
      Bool.not(accepted(Sql.Bytes, Sql.bytes_cell(Some{"\\xgg"}))), "Check bytea pairs")
    expect(accepted(Sql.JsonText, Sql.json_parameter(Json.Null{})) &&
      Bool.not(accepted(Sql.JsonText, Sql.json_parameter(Json.Number{"oops"}))) &&
      Bool.not(accepted(Sql.JsonText, Sql.json_parameter(Json.Arr{[Json.Number{"1,2"}]}))) &&
      Bool.not(accepted(Sql.JsonText, Sql.json_text("{"))), "Reject invalid SQL JSON parameters")
