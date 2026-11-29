import Base
import ../Metadata.bend as Db
import ../Probe.bend as Probe
import ../../scripts/Tooling/Document.bend as Doc
import ../../scripts/Tooling/JsonEqual.bend as Equal
import ../../scripts/Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

def item(value: Json.Json, n: Nat) -> Json.Json:
  Maybe.default(&2, Json.Json, List.get(&2, Json.Json, Doc.items(value), n), Json.Null{})

def count(array: Json.Json) -> Nat:
  List.length(&2, Json.Json, Doc.items(array))

def following(parts: String & String) -> String:
  (_, rest) = parts
  rest

@unsafe
def older(tree: String) -> String:
  match tree:
    case SNil{}: ""
    case SCon{+h, +rest}:
      Lex.select(String, String.starts_with(tree, " :varnullingrels (b"), _ => older(following(Text.split_first(rest, ')'))),
        _ => SCon{h, older(rest)})

def facts(+observed: Json.Json, expected: Json.Json, cardinality: String, +sql: String) -> IO(Unit):
  Probe.expect(Equal.equal(Doc.get(observed, "nullable"), expected) && String.eq(Doc.text(Doc.get(observed, "cardinality")), cardinality), "Unexpected inference for " ++ sql)

def query(test: Json.Json, +db: Db.Database) -> IO(Unit):
  match test:
    case Json.Arr{Json.Str{+sql} <> Json.Str{+mode} <> +nullable <> Nil{}}:
      do IO<Unit>:
        +description : Json.Json <- Db.describe(db, sql, Json.Arr{[]})
        +params : Json.Json = item(description, 0n)
        +size : Json.Json = Json.Number{Nat.show(count(item(description, 1n)))}
        +analysis : Json.Json <- Db.request(db, [Json.Str{"analysis"}, Json.Str{sql}, params, size])
        expanded : Json.Json <- Db.describe(db, Doc.text(item(analysis, 0n)), params)
        Probe.expect(Equal.equal(description, expanded), "Expansion changed result metadata for " ++ sql)
        facts(item(analysis, 2n), nullable, mode, sql)
        Lex.select(IO(Unit), String.contains(sql, " JOIN "), _ =>
          do IO<Unit>:
            inferred : Json.Json <- Db.request(db, [Json.Str{"infer"}, Json.Str{older(Doc.text(item(analysis, 1n)))}, size])
            facts(inferred, nullable, mode, sql), _ => do IO<Unit>: return Unit{})
    case _: IO.die(Unit, 1, "Invalid analysis fixture")

def queries(lines: List<&2, String>, +db: Db.Database) -> IO(Unit):
  match lines:
    case Nil{}:
      do IO<Unit>:
        return Unit{}
    case head <> rest:
      do IO<Unit>:
        test : Json.Json <- Probe.parse(Json.parse(head))
        query(test, db)
        queries(rest, db)

type Frozen is Data:
  Frozen{sql: String, description: Json.Json}

def freeze(+db: Db.Database, +sql: String) -> IO(Frozen):
  do IO<Frozen>:
    +description : Json.Json <- Db.describe(db, sql, Json.Arr{[]})
    analysis : Json.Json <- Db.request(db, [Json.Str{"analyze"}, Json.Str{sql}, item(description, 0n)])
    return Frozen{Doc.text(item(analysis, 0n)), description}

def unchanged(db: Db.Database, expected: Frozen) -> IO(Unit):
  Frozen{sql, +description} = expected
  do IO<Unit>:
    actual : Json.Json <- Db.describe(db, sql, item(description, 0n))
    Probe.expect(Equal.equal(actual, description), "Frozen star changed after adding a column")

def frozen(+db: Db.Database, file: String) -> IO(Unit):
  +sql : String = "SELECT * FROM articles WHERE id = $1"
  do IO<Unit>:
    queries(String.lines(String.trim(file)), db)
    before : Json.Json <- Db.describe(db, sql, Json.Arr{[]})
    read : Frozen <- freeze(db, sql)
    update : Frozen <- freeze(db, "UPDATE articles SET title = $1 RETURNING *")
    _ : Json.Json <- Db.execute(db, "alter table articles add column added_later text")
    unchanged(db, read)
    unchanged(db, update)
    after : Json.Json <- Db.describe(db, sql, Json.Arr{[]})
    Probe.expect(Nat.is_eq(count(item(after, 1n)), Nat.add(count(item(before, 1n)), 1n)), "Expected SELECT * to include the new column")
    IO.print("PASS PostgreSQL analysis of cardinality, nullability and frozen stars across schema changes")
