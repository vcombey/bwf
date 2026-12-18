import Base
import bend-web-framework@0.1.2.0/Postgres.bend as Pg
import ./SqlDomains.bend as Domains
import bend-web-framework@0.1.2.0/Sql.bend as Sql
import bend-web-framework@0.1.2.0/Session.bend as Session

type Labels is Data:
  Labels{labels: List<&2, String>}

def decoded_failure(correct: Bool) -> IO(Unit):
  match correct:
    case True{}: IO.print("PASS TypedSQL rolls back writes on Bend decode failures including modifying CTEs")
    case False{}: IO.die(Unit, 1, "Expected an array element error from the Bend decoder")

def verify_projection(explicit: Sql.Outcome(Maybe<&2, Labels>), implicit: Sql.Outcome(Maybe<&2, Labels>),
                      cte: Sql.Outcome(Labels), persisted: Sql.Outcome(Bool)) -> IO(Unit):
  match explicit implicit cte persisted:
    case Fail{+a} Fail{b} Fail{c} Done{False{}}:
      decoded_failure(String.eq(a, "Unexpected SQL NULL array element") && String.eq(a, b) && String.eq(a, c))
    case _ _ _ _: IO.die(Unit, 1, "Expected failed projections and no committed rows")

def check_projection(+db: String) -> IO(Unit):
  do IO<Unit>:
    +email : String <- Session.random_token(16n)
    explicit <- sql(db) as Labels """
      INSERT INTO users (email, password_hash) VALUES (${email}, 'unused')
      RETURNING '{NULL}'::text[] AS labels
    """
    implicit <- sql as Labels """
      INSERT INTO users (email, password_hash) VALUES (${email}, 'unused')
      RETURNING '{NULL}'::text[] AS labels
    """
    cte <- sql as Labels """
      WITH inserted AS (INSERT INTO users (email, password_hash) VALUES (${email}, 'unused'))
      SELECT '{NULL}'::text[] AS labels
    """
    persisted <- sql(db) """SELECT EXISTS(SELECT FROM users WHERE email = ${email})"""
    verify_projection(explicit, implicit, cte, persisted)

def verify_errors(first: Result<&2, &2, Sql.DatabaseError, Sql.Integer>,
                  second: Result<&2, &2, Sql.DatabaseError, Sql.Rows>, persisted: Sql.Outcome(Bool)) -> IO(Unit):
  match first second persisted:
    case Fail{Sql.UniqueViolation{}} Fail{Sql.UniqueViolation{}} Done{False{}}:
      IO.print("PASS unique violations during execution and deferred commit are typed and rolled back")
    case _ _ _: IO.die(Unit, 1, "Expected two unique violations and no committed rows")

def check_errors(+db: String) -> IO(Unit):
  do IO<Unit>:
    +mail : String <- Session.random_token(16n)
    duplicate <- sql """
      INSERT INTO users (email, password_hash) VALUES (${mail}, 'unused'), (${mail}, 'unused')
    """
    delayed : Result<&1, &1, U32 & String, List<&2, Sql.Rows>> <- Pg.transaction(db, [
      Pg.Statement{"CREATE TEMP TABLE deferred_test (v int UNIQUE DEFERRABLE INITIALLY DEFERRED) ON COMMIT DROP", []},
      Pg.Statement{"INSERT INTO deferred_test VALUES (1), (1)", []}])
    persisted <- sql(db) """SELECT EXISTS(SELECT FROM users WHERE email = ${mail})"""
    verify_errors(Sql.classified(Sql.Integer, duplicate), Sql.classified(Sql.Rows, Sql.first(delayed)), persisted)

def projected(+db: String) -> IO(Sql.Outcome(Unit)):
  do IO<Sql.Outcome(Unit)>:
    check_projection(db)
    check_errors(db)
    return Done{Unit{}}

def verified(result: Sql.Outcome(Unit)) -> IO(Unit):
  match result:
    case Fail{error}: IO.die(Unit, 1, error)
    case Done{_}: do IO<Unit>: return Unit{}

def main() -> IO(Unit):
  do IO<Unit>:
    +db : String <- IO.try(String, IO.get_env("DATABASE_URL"))
    result : Sql.Outcome(Unit) <- Sql.with_application_pool(Unit, db, 1, _ => projected(db))
    Domains.run()
    verified(result)
