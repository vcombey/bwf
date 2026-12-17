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
    "Comment": {"type":"object", "properties":{"id":{"$ref":"#/components/schemas/CommentId"}, "body":{"type":"string"}},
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
        CREATE TABLE articles (id integer PRIMARY KEY, slug text NOT NULL, published boolean NOT NULL, "display name" text);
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
    generated = (app/"Gen/Types.bend").read_text()
    assert "type CommentId " not in generated and "type ArticleCommentId " in generated
    assert "Db.openapi.yaml" not in generated
    catalog = json.loads((app/"Gen/Db.openapi.yaml").read_text().split("\n", 1)[1])["components"]["schemas"]
    assert catalog["ArticleCommentArticleId"] == {"$ref":"#/components/schemas/ArticleId"}
    assert catalog["ArticleCommentId"]["maximum"] == 2147483647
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
