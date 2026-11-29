import json
from pathlib import Path
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]


def run(command, expected_error=None):
    result = subprocess.run(command, cwd=ROOT, text=True, capture_output=True, timeout=600)
    diagnostic = result.stdout + result.stderr
    if expected_error is None:
        assert result.returncode == 0, diagnostic
    else:
        assert result.returncode != 0 and expected_error in diagnostic, diagnostic
    return result.stdout


def main(targets):
    catalog = {
        "default": "en",
        "locales": {
            code: {
                "greet": ".input {$name :string}\n{{Bonjour {$name}}}",
                "count_items": ".input {$count :integer}\n.match $count\n"
                               "one {{one}}\nfew {{few}}\nmany {{many}}\n"
                               "0 {{zero exactly}}\n* {{{$count} other}}",
                "number": ".input {$count :integer}\n{{{$count}}}",
                "named_count": ".input {$name :string}\n.input {$count :integer}\n{{{$name} ({$count})}}"
                               if code == "en" else
                               ".input {$count :integer}\n.input {$name :string}\n{{{$count} pour {$name}}}",
            } for code in ["en", "fr", "pl", "hi", "ar-EG"]
        },
    }
    valid = json.dumps(catalog, ensure_ascii=False)
    main_source = r"""import Base
import ./messages.mf2.json as M
import Bwf.I18n as I18n

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print(M.count_items(M.Fr{}, 0n))
    IO.print(M.count_items(M.Fr{}, 1n))
    IO.print(M.count_items(M.Pl{}, 22n))
    IO.print(M.count_items(M.Pl{}, 25n))
    IO.print(M.count_items(M.Fr{}, 1000000n))
    IO.print(M.number(M.Fr{}, 1234567n))
    IO.print(M.number(M.Hi{}, 123456789n))
    IO.print(M.number(M.Ar_EG{}, 1234n))
    IO.print(M.greet(M.Fr{}, "\"<&>"))
    IO.print(M.named_count(M.Fr{}, 3n, "Ada"))
    IO.print(M.locale_code(I18n.preferred(~M.Locale, ~M.locale_from_code, M.En{}, "en;q=0.3, FR-ca;q=0.8")))
    IO.print(M.locale_code(I18n.preferred(~M.Locale, ~M.locale_from_code, M.En{}, "fr;q=0, en;q=0.2")))
    IO.print(M.locale_code(I18n.preferred(~M.Locale, ~M.locale_from_code, M.En{}, "de, *")))
"""
    with tempfile.TemporaryDirectory(prefix="bwf-i18n-") as scratch:
        project = Path(scratch)
        source = project / "main.bend"
        messages = project / "messages.mf2.json"
        source.write_text(main_source, encoding="utf-8")
        messages.write_text(valid, encoding="utf-8")

        def build(mode, target="native", output=""):
            return [str(ROOT / "scripts/bwf-compile"), str(ROOT), mode,
                    str(source), str(output), target, "0", "0"]

        expected = [
            "zero exactly", "one", "few", "many", "many", "1\u202f234\u202f567",
            "12,34,56,789", "١٬٢٣٤", 'Bonjour "<&>', "3 pour Ada", "fr", "en", "en",
        ]
        artifacts = []
        for target in targets:
            artifact = project / ("app.js" if target == "js" else "app")
            run(build("compile", target, artifact))
            artifacts.append(["bun", str(artifact)] if target == "js" else [str(artifact)])
        messages.unlink()
        for command in artifacts:
            assert run(command).splitlines() == expected, command

        if "native" in targets:
            native = project / "app"
            messages.write_text(valid.replace("Bonjour", "Salut"), encoding="utf-8")
            run(build("compile", "native", native))
            assert 'Salut "<&>' in run([str(native)]), "native build served stale translations"

        # All of these fail through BWF's normal check pipeline.
        cases = [
            ("missing", None, "fr: greet: missing message"),
            ("name", ".input {$person :string}\n{{{$person}}}", "fr: greet: missing input $name"),
            ("type", ".input {$name :integer}\n{{{$name}}}", "$name must remain :string"),
            ("variable", ".input {$name :string}\n{{{$other}}}", "Undeclared input $other"),
            ("syntax", ".input {$name :string}\n{{Broken", "fr: greet:"),
            ("options", ".input {$name :string style=anything}\n{{{$name}}}", "without options"),
        ]
        for name, replacement, diagnostic in cases:
            modified = json.loads(valid)
            language = modified["locales"]["fr"]
            if name == "missing":
                del language["greet"]
            else:
                language["greet"] = replacement
            messages.write_text(json.dumps(modified), encoding="utf-8")
            run(build("check"), diagnostic)

        duplicate = valid.replace('"greet":', '"greet": "duplicated", "greet":', 1)
        messages.write_text(duplicate, encoding="utf-8")
        run(build("check"), "duplicate key greet")
        messages.write_text(valid, encoding="utf-8")
        for call, failure in [
            ('M.count_items(M.Fr{}, "3")', "Nat"),
            ("M.count_items(M.Fr{})", "String"),
            ("M.absent_message(M.Fr{})", "absent_message"),
        ]:
            source.write_text("import Base\nimport ./messages.mf2.json as M\n\n"
                              "def main() -> IO(Unit):\n  IO.print(" + call + ")\n", encoding="utf-8")
            run(build("check"), failure)
    print("MF2 catalogs, " + "/".join(targets) + " rendering and compile-time rejections passed")


if __name__ == "__main__":
    main(sys.argv[1:] or ["js", "native"])
