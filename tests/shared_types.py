"""Compile a standalone application's HTTP routes and SQL against migrated columns."""
import json
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
BWF = ROOT / "scripts/bwf"
SOURCE = '''import Base
import ./Gen/Types.bend as Gen
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text
import bend-web-framework@0.1.2.0/Sql.bend as Sql

def remove(db: String, comment: Gen.ArticleCommentId, page: Gen.PageNumber) -> IO(Sql.Outcome(Maybe<&2, Gen.ArticleCommentId>)):
  sql(db) """DELETE FROM article_comments WHERE id = ${comment} RETURNING id"""

def update(db: String, comment: Gen.ArticleCommentId, page: Gen.PageNumber) -> IO(Sql.Outcome(Maybe<&2, Gen.ArticleCommentId>)):
  sql(db) """UPDATE article_comments SET body = 'edited' WHERE id = ${comment} RETURNING id"""

def find(db: String, slug: Gen.ArticleSlug, name: Gen.Username) -> IO(Sql.Outcome(List<&2, Gen.Article>)):
  sql(db) as Gen.Article """SELECT * FROM articles WHERE slug = ${slug}"""

def comments(db: String, article: Gen.ArticleId) -> IO(Sql.Outcome(List<&2, Gen.Comment>)):
  sql(db) as Gen.Comment """SELECT id, body FROM article_comments WHERE article_id = ${article}"""

def revise(db: String, +row: Gen.Article) -> IO(Sql.Outcome(Maybe<&2, Gen.ArticleTitle>)):
  sql(db) """UPDATE articles SET title = ${Gen.Article.title(row)}, body = ${Gen.Article.body(row)},
    views = ${Gen.Article.views(row)}, updated_at = ${Gen.Article.updated_at(row)}
    WHERE id = ${Gen.Article.id(row)} RETURNING title"""

def remove_button(row: Gen.ArticleComment) -> Html.Html:
  comment = Gen.ArticleComment.id(row)
  <button hx-delete={url("/comments/{comment}")}>Delete</button>

def parent(row: Gen.ArticleComment) -> Gen.ArticleId:
  Gen.ArticleComment.article_id(row)
'''
REF = "./Gen/Db.openapi.yaml#/components/schemas/"
SCHEMAS = {
    "CommentId": {"$ref": REF+"ArticleCommentId", "minimum": 1},
    "Slug": {"$ref": REF+"ArticleSlug"},
    "Published": {"$ref": REF+"ArticlePublished"},
    "Username": {"$ref": REF+"Username"},
    "PageNumber": {"type": "integer", "minimum": 0, "maximum": 100},
    "CommentText": {"$ref": REF+"ArticleCommentBody"},
    "Comment": {"type":"object", "properties":{"id":{"$ref":"#/components/schemas/CommentId"}, "body":{"$ref":"#/components/schemas/CommentText"}},
                "required":["id","body"], "additionalProperties":False},
}
DOC = {
    "openapi":"3.1.0", "info":{"title":"Shared","version":"1"},
    "components":{"schemas":SCHEMAS}, "x-bwf-models":list(SCHEMAS),
    "paths":{"/comments/{comment}":{"delete":{
        "operationId":"deleteComment", "responses":{"204":{"description":"Deleted"}},
        "parameters":[{"in":"path","name":"comment","required":True,"schema":{"$ref":"#/components/schemas/CommentId"}}]}}},
}

with TemporaryDirectory() as tmp:
    app = Path(tmp)
    (app/".bwf-project").write_bytes((ROOT/"templates/application/.bwf-project").read_bytes())
    (app/"Migrations").mkdir()
    (app/"Migrations/001.sql").write_text("""
        CREATE TABLE users (id uuid PRIMARY KEY, username text NOT NULL);
        CREATE TABLE articles (id integer PRIMARY KEY, slug text NOT NULL, published boolean NOT NULL, "display name" text,
            title text NOT NULL, body text NOT NULL, views integer NOT NULL, likes integer NOT NULL,
            created_at timestamptz NOT NULL, updated_at timestamptz NOT NULL, labels text[], tags text[],
            metadata jsonb, score numeric, raw bytea);
        CREATE TABLE article_comments (id integer PRIMARY KEY, article_id integer NOT NULL REFERENCES articles(id), body text NOT NULL);
    """)

    def check(source=SOURCE, *errors):
        (app/"openapi.json").write_text(json.dumps(DOC))
        (app/"main.bend").write_text(source)
        result = run([BWF,"check"],cwd=app,capture_output=True,text=True)
        log = result.stdout+result.stderr
        assert (result.returncode != 0) == bool(errors) and all(t in log for t in errors), log
        print("OK", *errors, flush=True)

    check()
    check(SOURCE.replace("title = ${Gen.Article.title(row)}", "title = body"),
          "Incompatible SQL column identities", "ArticleTitle", "ArticleBody")
    generated = (app/"Gen/Types.bend").read_text()
    assert "type CommentId " not in generated and "type ArticleCommentId " in generated
    assert "Db.openapi.yaml" not in generated
    catalog = json.loads((app/"Gen/Db.openapi.yaml").read_text().split("\n", 1)[1])["components"]["schemas"]
    assert catalog["ArticleCommentArticleId"] == {"$ref":"#/components/schemas/ArticleId"}
    assert catalog["ArticleCommentId"]["maximum"] == 2147483647
    for field in ("Title", "Body", "Views", "Likes", "CreatedAt", "UpdatedAt", "Tags", "Labels", "Metadata", "Score", "Raw"):
        assert "type Article"+field+" " in generated, field
    for target, wrong in [("title","body"), ("views","likes"), ("updated_at","created_at")]:
        check(SOURCE.replace("Gen.Article."+target+"(row)", "Gen.Article."+wrong+"(row)"),
              "Article"+target.title().replace("_",""),"Article"+wrong.title().replace("_",""))
    check(SOURCE.replace("Gen.Article.title(row)", '"raw"'), "ArticleTitle","String")
    tags = SOURCE + '''
def tag(db: String, values: List<&2, Gen.ArticleTags>) -> IO(Sql.Outcome(List<&2, Gen.ArticleId>)):
  sql(db) """UPDATE articles SET tags = ${values} RETURNING id"""
'''
    check(tags)
    check(tags.replace("Gen.ArticleTags", "Gen.ArticleLabels"),"ArticleTags","ArticleLabels")
    # A browser posts strings. Only the HTTP decoder and explicit constructors
    # can turn them into a key. The view and SQL both consume that same key.
    id_schema = {"$ref":"#/components/schemas/CommentId"}
    DOC["paths"]["/pick"] = {
        "post":{"operationId":"pick","requestBody":{"required":True,"content":{
            "application/x-www-form-urlencoded":{"schema":{"type":"object", "additionalProperties":False,
                "properties":{"comment":id_schema},"required":["comment"]}}}},
            "responses":{"204":{"description":"OK"}}},
        "get":{"operationId":"filterComments","parameters":[
            {"name":"comment","in":"query","schema":{"type":"array","items":id_schema}}],
            "responses":{"204":{"description":"OK"}}},
    }
    imports = '''import Base
import ./Gen/Types.bend as Gen
import bend-web-framework@0.1.2.0/Html.bend as Html
import bend-web-framework@0.1.2.0/Text.bend as Text
'''
    field = '''def field(id: Gen.ArticleCommentId) -> Html.Html:
  <input type="hidden" name="comment" value={id} />
'''
    view = '''def view(+id: Gen.ArticleCommentId) -> Html.Html:
  <>
    <form method="post" action={url("/pick")}>{field(id)}</form>
    <form method="get" action={url("/pick")}>
      <select multiple name="comment"><option value={id}>Comment</option></select>
    </form>
  </>
'''
    program = '''def converted(n: U32) -> Result<&2, &2, String, Html.Html>:
  do Result<&2, &2, String, Html.Html>:
    id : Gen.ArticleCommentId <- Gen.make_ArticleCommentId(n)
    return view(id)

def display(result: Result<&2, &2, String, Gen.PickBody>) -> String:
  match result:
    case Fail{_}: "invalid"
    case Done{Gen.PickBody{id}}: Html.render(view(id))

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print(display(Gen.decode_PickBody([Text.Field{"comment","42"}])))
    IO.print(display(Gen.decode_PickBody([Text.Field{"comment","0"}])))
    IO.print(display(Gen.decode_PickBody([Text.Field{"comment","2147483648"}])))
    IO.print(display(Gen.decode_PickBody([Text.Field{"comment","bad"}])))
'''
    html = imports + field + view
    check(html+program)
    result = run([BWF,"test","--entry","main.bend"],cwd=app,capture_output=True,text=True)
    assert result.returncode == 0 and result.stdout.count('value="42"') == 2, result.stdout+result.stderr
    assert result.stdout.splitlines()[-3:] == ["invalid"]*3, result.stdout
    check(html.replace('value={id}', 'value="42"',1),"decode_ArticleCommentId")
    check(html.replace('value={id}', 'value={42}',1),"ArticleCommentId","U32")
    check(html.replace('value={id}', 'value={Gen.encode_ArticleCommentId(id)}',1),"ArticleCommentId","String")
    check(html.replace("Gen.ArticleCommentId","Gen.ArticleId"),"ArticleCommentId","ArticleId")
    check(html.replace("option value={id}",'option value="42"'),"decode_ArticleCommentId")
    del DOC["paths"]["/pick"]
    # A title and body are both text, but cannot be interchanged in a view.
    DOC["paths"]["/edit"] = {"post":{"operationId":"editArticle","requestBody":{"required":True,"content":{
        "application/x-www-form-urlencoded":{"schema":{"type":"object","additionalProperties":False,
            "properties":{"title":{"$ref":REF+"ArticleTitle"},"body":{"$ref":REF+"ArticleBody"}},
            "required":["title","body"]}}}}, "responses":{"204":{"description":"OK"}}}}
    edit_form = imports + '''def edit(+title: Gen.ArticleTitle, +body: Gen.ArticleBody) -> Html.Html:
  <form method="post" action={url("/edit")}>
    <input name="title" value={title} />
    <textarea name="body">{body}</textarea>
  </form>
'''
    check(edit_form)
    check(edit_form.replace("value={title}", "value={body}"), "ArticleTitle", "ArticleBody")
    check(edit_form.replace("{body}</textarea>", "{title}</textarea>"), "ArticleBody", "ArticleTitle")
    check(edit_form.replace("value={title}", 'value="plain text"'), "decode_ArticleTitle")
    del DOC["paths"]["/edit"]
    check()
    result = run([BWF,"sync"],cwd=app,capture_output=True,text=True)
    assert result.returncode == 0, result.stdout+result.stderr
    route = (app/"routes/comments/_comment/delete.bend").read_text()
    assert "Gen.ArticleCommentId" in route, route
    check(SOURCE.replace("Gen.ArticleComment.id(row)", "Gen.ArticleComment.article_id(row)"), "ArticleCommentId","ArticleId")
    for stmt in ("DELETE FROM article_comments", "UPDATE article_comments SET body = 'edited'"):
        check(SOURCE.replace(stmt+" WHERE id = ${comment}",stmt+" WHERE id = ${page}"), "ArticleCommentId", "Sql.Integer")
    check(SOURCE.replace("SET body = 'edited'", "SET article_id = ${comment}"), "ArticleCommentId","ArticleId")
    check(SOURCE.replace("${slug}", "${name}"),"ArticleSlug","Username")
    check(SOURCE.replace("SELECT id, body", "SELECT 42::integer AS id, body"), "ArticleCommentId","Sql.Integer")
    check(SOURCE.replace("SELECT id, body", "SELECT article_id AS id, body"), "ArticleCommentId","ArticleId")
    for stmt, expected in [
        ("DELETE FROM article_comments WHERE id = COALESCE(${raw}, id)", "ArticleCommentId"),
        ("DELETE FROM article_comments WHERE id::bigint = ${raw}::bigint", "ArticleCommentId"),
        ("WITH vals AS (SELECT ${raw}::int AS k) DELETE FROM article_comments USING vals WHERE id = vals.k", "ArticleCommentId"),
        ("DELETE FROM article_comments WHERE id IN (SELECT ${raw}::int)", "ArticleCommentId"),
        ("DELETE FROM article_comments WHERE id IN (${raw}, 7)", "ArticleCommentId"),
        ("UPDATE article_comments SET article_id = ${raw}::bigint", "ArticleId"),
        ("INSERT INTO article_comments (id, article_id, body) VALUES (1, 1, 'a'), (2, ${raw}, 'b')", "ArticleId"),
        ("INSERT INTO article_comments (id, article_id, body) SELECT 1, ${raw}, 'a'", "ArticleId"),
    ]:
        query = '''
def wrong(db: String, raw: Sql.Integer) -> IO(Sql.Outcome(List<&2, Gen.ArticleCommentId>)):
  sql(db) """''' + stmt + ' RETURNING id"""\n'
        check(SOURCE+query, expected, "Sql.Integer")
    check(SOURCE.replace("${comment}", "${42}",1), "ArticleCommentId","U32")
    check(SOURCE.replace("SET body = 'edited'", "SET body = ${slug}").replace(
        "def update(db: String,", "def update(db: String, slug: Gen.ArticleSlug,"), "ArticleCommentBody", "ArticleSlug")
    check(SOURCE.replace("UPDATE article_comments SET body = 'edited' WHERE id = ${comment}",
        "WITH vals AS (SELECT ${comment}::int AS k) UPDATE article_comments SET article_id = vals.k FROM vals WHERE id = vals.k"),
        "incompatible column types")
    check("""import Base
import bend-web-framework@0.1.2.0/Sql.bend as Sql
def wrong(db: String, raw: Sql.Integer) -> IO(Sql.Outcome(Maybe<&2, String>)):
  sql(db) \"\"\"DELETE FROM article_comments WHERE id = ${raw} RETURNING body\"\"\"
""", "ArticleCommentId", "Sql.Integer")
    SCHEMAS["Article"] = {"type":"string"}
    check(SOURCE,"Gen.Article","articles","openapi.json")
    del SCHEMAS["Article"]
    DOC["paths"]["/comments/{comment}"]["delete"]["parameters"][0]["schema"]["$ref"] = REF+"ArticleId"
    SCHEMAS["ArticleId"] = {"type":"integer"}
    check(SOURCE,"Gen.ArticleId","articles.id","openapi.json")
    del SCHEMAS["ArticleId"]
    DOC["paths"]["/comments/{comment}"]["delete"]["parameters"][0]["schema"]["$ref"] = "#/components/schemas/CommentId"
    SCHEMAS["CommentId"]["minimum"] = 2147483648
    check(SOURCE,"CommentId","empty constraint interval")
    SCHEMAS["CommentId"]["minimum"] = 1
    SCHEMAS["Slug"]["$ref"] = REF+"Missing"
    check(SOURCE,"Unknown","Missing")
