import Base
import ../Dialect/Source.bend as Source
import ../Tooling/Host.bend as Host
import ../Tooling/Paths.bend as Paths
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text
import ../../libs/json/Json.bend as Json

# Use TypedSQL's nominal table spelling. An absent, unvalidated, composite
# or ambiguous foreign key cannot confer a nominal identity.
def query() -> String:
  "select min(case when n.nspname = 'public' then t.relname::text " ++
  "else n.nspname::text || '.' || t.relname::text end) " ++
  "from pg_catalog.pg_constraint c " ++
  "join pg_catalog.pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1] " ++
  "join pg_catalog.pg_class t on t.oid = c.confrelid " ++
  "join pg_catalog.pg_namespace n on n.oid = t.relnamespace " ++
  "where c.conrelid = pg_catalog.to_regclass('bwf_sessions') and a.attname = 'user_id' " ++
  "and a.atttypid = 'uuid'::regtype and c.contype = 'f' and c.convalidated and cardinality(c.conkey) = 1 " ++
  "having count(distinct t.oid) = 1"

def package() -> String:
  "bend-web-framework@0.1.2.0/"

# These modules share Session, Context or Response in their signatures.
# Stage the SQL boundary together with SessionKey so the generated code and
# application share the same Id proof even with a pinned BendHub dependency.
def modules() -> List<&2,String>:
  ["Server.bend","Action.bend","Session.bend","Auth.bend","Csrf.bend","Controller.bend","Contract.bend",
   "Router.bend","Mcp.bend","Layout.bend","PageRouter.bend"]

def rewrite(parsed: Maybe<&2,Text.Field>, +line: String, +prefix: String, +internal: Bool) -> String:
  match parsed:
    case None{}: line
    case Some{Text.Field{+alias,+path}}:
      +name = Paths.basename(path)
      +local = List.contains(~String,~String.eq,modules(),name) || List.contains(~String,~String.eq,["SessionKey.bend","Sql.bend","Formats.bend","Postgres.bend","CheckedJson.bend"],name)
      +library = internal && String.starts_with(path,".")
      Lex.select(String,library || (local && String.eq(path,package() ++ name)),
        _ => "import " ++ Text.choose(String,local,prefix,package()) ++ name ++ " as " ++ alias,
        _ => line)

def lines(items: List<&2,String>, +prefix: String, +internal: Bool) -> List<&2,String>:
  match items:
    case Nil{}: []
    case +line <> rest: rewrite(Source.import_line(line),line,prefix,internal) <> lines(rest,prefix,internal)

def specialize(+code: String, prefix: String) -> String:
  match prefix:
    case SNil{}: code
    case _: String.join(lines(String.lines(code),prefix,False{}),"\n")

def copy_modules(items: List<&2,String>, +source: String, +target: String) -> IO(Unit):
  match items:
    case Nil{}: do IO<Unit>: return Unit{}
    case +name <> rest:
      do IO<Unit>:
        code : String <- Host.read(source ++ "/" ++ name)
        Host.write(target ++ "/" ++ name,String.join(lines(String.lines(code),"./",True{}),"\n"))
        copy_modules(rest,source,target)

def key(+table: String) -> String:
  "import Base\nimport ./Sql.bend as Sql\n\n" ++
  "def Id() -> Data:\n  Sql.Id<" ++ String.quote(table) ++ ">\n\n" ++
  "def decode(value: String) -> Result<&2, &2, String, Id>:\n  Sql.make_id(" ++ String.quote(table) ++ ", value)\n\n" ++
  "def encode(value: Id) -> String:\n  Sql.id_value(" ++ String.quote(table) ++ ", value)\n"

def session_key(rows: Json.Json, source: String, target: String) -> IO(Unit):
  match rows:
    case Json.Arr{[Json.Arr{[Json.Str{table}]}]}: Host.write(target ++ "/SessionKey.bend",key(table))
    case _: copy_modules(["SessionKey.bend"],source,target)

def copy_sql(+libs: String, +target: String) -> IO(Unit):
  +pg = libs ++ "/postgres_runtime"
  do IO<Unit>:
    copy_modules(["Formats.bend"],libs ++ "/openapi",target)
    copy_modules(["CheckedJson.bend"],libs ++ "/json",target)
    copy_modules(["Sql.bend"],libs ++ "/sql",target)
    copy_modules(["Postgres.bend"],pg,target)
    Host.command("mkdir",["-p","--",target ++ "/effs"])
    Host.command("cp",["--",pg ++ "/effs/transaction.c",pg ++ "/effs/transaction.js",target ++ "/effs/"])

def generate(rows: Json.Json, +root: String, +target: String) -> IO(Unit):
  do IO<Unit>:
    Host.command("mkdir",["--",target])
    copy_sql(root ++ "/libs",target)
    session_key(rows,root ++ "/src/Bwf",target)
    copy_modules(modules(),root ++ "/src/Bwf",target)
