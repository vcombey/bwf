"""Check session types against migrations in an independent BWF project."""
import os
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
BWF = ROOT / "scripts/bwf"
SOURCE = '''import Base
import bend-web-framework@0.1.2.0/Controller.bend as Controller
import bend-web-framework@0.1.2.0/Session.bend as Session
import bend-web-framework@0.1.2.0/Contract.bend as Contract
import bend-web-framework@0.1.2.0/Sql.bend as Sql

def actor(context: Controller.SignedIn) -> KEY:
  Controller.SignedIn{_, id, _} = context
  id

def reader(session: Session.Session) -> Maybe<&2, KEY>:
  Session.user_id(session)

def visitor(request: Contract.Visitor) -> Maybe<&2, KEY>:
  Contract.Visitor{_, user} = request
  user
'''
QUERY = '''
def account(context: Controller.SignedIn) -> IO(Sql.Outcome(Maybe<&2, Sql.Id<"members">>)):
  id : Session.UserId = Controller.signed_in_user(context)
  sql """SELECT id FROM members WHERE id = ${id} LIMIT 1"""
'''

with TemporaryDirectory() as tmp:
    app = Path(tmp)
    env = dict(os.environ, BEND_LIB=os.environ.get("BEND_LIB", str(Path.home() / ".bend/lib")))
    (app / ".bwf-project").write_bytes((ROOT / "templates/application/.bwf-project").read_bytes())

    def check(key, query="", fail=False):
        (app / "main.bend").write_text(SOURCE.replace("KEY", key) + query)
        result = run([BWF, "check"], env=env, cwd=app, text=True, capture_output=True)
        log = result.stdout + result.stderr
        if fail:
            assert result.returncode and all(word in log for word in fail), log
        else:
            assert result.returncode == 0, log

    check("String")
    (app / "Migrations").mkdir()
    migration = app / "Migrations/001_accounts.sql"
    migration.write_text("""
        CREATE TABLE members (id uuid PRIMARY KEY);
        CREATE TABLE bwf_sessions (user_id uuid REFERENCES members(id));
    """)
    check('Sql.Id<"members">')
    check('Sql.Id<"members">', QUERY)
    check('Sql.Id<"users">', fail=("users", "actor"))
    check('Sql.Id<"members">', """
def swapped(token: Session.Token, csrf: Session.CsrfToken) -> Session.Session:
  Session.Session{csrf, token, None{}}
""", fail=("swapped", "CsrfToken", "Token"))
    migration.write_text("""
        CREATE SCHEMA accounts;
        CREATE TABLE accounts.members (id uuid PRIMARY KEY);
        CREATE TABLE bwf_sessions (user_id uuid REFERENCES accounts.members(id));
    """)
    check('Sql.Id<"accounts.members">')
    migration.write_text("CREATE TABLE bwf_sessions (user_id uuid);")
    check("String")
    migration.write_text("""
        CREATE TABLE members (id uuid PRIMARY KEY);
        CREATE TABLE bwf_sessions (user_id uuid);
        ALTER TABLE bwf_sessions ADD FOREIGN KEY (user_id) REFERENCES members(id) NOT VALID;
    """)
    check("String")
    migration.write_text("""
        CREATE TABLE members (id uuid PRIMARY KEY);
        CREATE TABLE admins (id uuid PRIMARY KEY);
        CREATE TABLE bwf_sessions (user_id uuid REFERENCES members(id) REFERENCES admins(id));
    """)
    check("String")
    print("PASS session identity with and without SQL, foreign key target and untyped fallback")
