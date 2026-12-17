"""Integration check for the published release. Requires access to BendHub."""
import os
from pathlib import Path
import subprocess
import tempfile
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from release import bundle_package
PACKAGE = "bend-web-framework@0.1.2.0"
HASH = "0x1fba3f9fe542ab5b0448ec463d318555"


def main():
    bend = subprocess.check_output([ROOT / "scripts/install-bend", ROOT], text=True).strip()
    cli = ROOT / "scripts/bwf"
    with tempfile.TemporaryDirectory(prefix="BwfHubTest") as folder:
        tmp = Path(folder)
        cache = tmp / "lib"
        env = dict(os.environ, BEND_LIB=str(cache))
        env.setdefault("BUN_CONFIG_MAX_HTTP_REQUESTS", "8")
        # A plain Bend consumer must be able to share types across modules
        # without the BWF CLI, generated sources or a populated package store.
        source = tmp / "main.bend"
        source.write_text(f"""import Base
import {PACKAGE}/Html.bend as Html
import {PACKAGE}/Controller.bend as Controller
import {PACKAGE}/Bwf.bend as All

def page(view: Html.Html) -> Controller.Response:
  Controller.render(view)

def main() -> String:
  Html.escape("<BWF>")
""")
        # Bend downloads all files concurrently and times out after 30 seconds.
        # Retry only registry diagnostics, never type or execution failures.
        for attempt in range(3):
            run = subprocess.run([bend, source], cwd=tmp, env=env, capture_output=True, text=True)
            if run.returncode == 0:
                break
            if attempt == 2 or "a file at https://hub.bend-lang.com/" not in run.stdout + run.stderr:
                raise RuntimeError(run.stdout + run.stderr)
            print("Retrying cold BendHub fetch", flush=True)
        assert "&lt;BWF&gt;" in run.stdout, run.stdout
        assert (cache / "names" / PACKAGE).read_text().strip() == HASH
        marker = Path("names") / PACKAGE
        bundle_package(cache, marker, tmp / "bundle")
        assert (tmp / "bundle" / HASH / "manifest").is_file()
        (cache / HASH / "Html.bend").write_text("tampered")
        try:
            bundle_package(cache, marker, tmp / "invalid")
        except ValueError as error:
            assert "Unexpected BendHub manifest" in str(error)
        else:
            raise AssertionError("Accepted a modified BendHub package")
        env["BEND_LIB"] = str(tmp / "bundle")
        env["BEND_HUB"] = "http://127.0.0.1:1"
        app = tmp / "demo"
        subprocess.run([cli, "new", app], env=env, cwd=tmp, check=True)
        for command in ("sync", "check"):
            subprocess.run([cli, command], cwd=app, env=env, check=True)
        for file in ("main.bend", "routes/get.bend", "Gen/Routes.bend", "Gen/Types.bend"):
            imports = [line.split()[1] for line in (app / file).read_text().splitlines()
                       if line.startswith("import ") and line != "import Base"]
            assert any(path.startswith(PACKAGE + "/") for path in imports), file
            assert all(path.startswith((PACKAGE + "/", "./", "../")) for path in imports), file
            assert not any("/src/Bwf/" in path or "/libs/" in path for path in imports), file
        print("PASS BendHub release, package identity and offline starter")


if __name__ == "__main__":
    main()
