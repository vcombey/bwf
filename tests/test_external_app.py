"""Build and run an application independent of examples/notes."""

import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest


class ExternalAppTest(unittest.TestCase):
    @unittest.skipUnless(
        os.environ.get("BWF_TEST_DATABASE_URL"), "set BWF_TEST_DATABASE_URL to run",
    )
    def test_compose_queries_and_view(self):
        cli = shutil.which("bwf")
        self.assertIsNotNone(cli, "run tests with the BWF CLI on PATH")
        env = {
            **os.environ,
            "DATABASE_URL": os.environ["BWF_TEST_DATABASE_URL"],
            "BEND_NO_TELEMETRY": "1",
        }
        with TemporaryDirectory() as tmp:
            app = Path(tmp)
            for name, content in {
                "bwf.toml": """[queries]
item = "item.sql"
flag = "flag.sql"
[views.card]
source = "card.bwf.html"
args = ["label"]
[routes.card]
path = "/card"
source = "card.bend"
""",
                "item.sql": "SELECT $1::text AS label WHERE $2::bool",
                "flag.sql": "SELECT NULL::bool AS enabled",
                "card.bwf.html": "<p>{label}</p>",
                "card.bend": """import Base
import ./generated/bwf_html.bend as Html
import ./generated/query_item.bend as Item
import ./generated/query_flag.bend as Flag
import ./generated/view_card.bend as Card

def show(rows: List<&2, Item.Row>, flags: List<&2, Flag.Row>) -> IO(Unit):
  match rows flags:
    case Item.Row{label} <> _ Flag.Row{None{}} <> _:
      Html.print_html(Card.render(Html.optional_text(label)))
    case _ _:
      IO.die(Unit, 1, "unexpected fixture rows")

def main() -> IO(Unit):
  do IO<Unit>:
    rows : List<&2, Item.Row> <- Item.run(Item.Params{"<outside>", True{}})
    flags : List<&2, Flag.Row> <- Flag.run(Flag.Params{})
    show(rows, flags)
""",
            }.items():
                (app / name).write_text(content, encoding="utf-8")

            subprocess.run([cli, "build"], cwd=app, env=env, check=True)
            html = subprocess.check_output(
                [app / "generated/bin/card"], cwd=app, env=env, text=True,
            )
            self.assertEqual(html.strip(), "<p>&lt;outside&gt;</p>")

            (app / "item.sql").write_text("SELECT missing_column", encoding="utf-8")
            invalid = subprocess.run(
                [cli, "build"], cwd=app, env=env, capture_output=True, text=True,
            )
            self.assertNotEqual(invalid.returncode, 0)
            self.assertIn("missing_column", invalid.stderr)
