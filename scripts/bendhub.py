#!/usr/bin/env python3
"""Build a flat BendHub release from the same sources as the local compiler."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BEND = ROOT / ".bwf/toolchains/2.0.41/bin/bend"


def prepare(tmp):
    store = tmp / "store"
    paths = json.loads(subprocess.check_output([
        ROOT / "scripts/bend-tool", "Dialect", "package", ROOT, store, "modern"
    ]))
    out = tmp / "release"
    (out / "effs").mkdir(parents=True)
    shutil.copyfile(ROOT / "LICENSE", out / "LICENSE")
    shutil.copyfile(ROOT / "docs/bendhub.md", out / "README.md")
    imports = ["import Base"]
    for name, address in sorted(paths.items()):
        source = store / address
        dest = out / source.name
        if dest.exists():
            raise ValueError(f"duplicate module {name}")
        # Keep relative dependencies inside the distribution. No consumer
        # needs this script or a mapping of framework module names.
        code = re.sub(r"^import (?:\.\.?/)(?:[^\s]+/)*([\w-]+\.bend) as ",
                      r"import ./\1 as ", source.read_text(), flags=re.M)
        for effect in re.findall(r'^\s*import "\./(effs/[\w-]+\.(?:c|js))"', code, re.M):
            data = (source.parent / effect).read_bytes()
            if (out / effect).exists() and (out / effect).read_bytes() != data:
                raise ValueError(f"duplicate effect {effect}")
            (out / effect).write_bytes(data)
        dest.write_text(code)
        imports.append(f"import ./{dest.name} as {dest.stem}")
    (out / "Bwf.bend").write_text("\n".join(imports) + "\n")
    return out


def digest(data):
    return hashlib.sha256(data).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--publish", action="store_true", help="publish permanently to BendHub")
    parser.add_argument("--name", help="optional BendHub name@version for publication")
    parser.add_argument("--install", type=Path, help="install by hash into this local BEND_LIB")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="BwfHub") as folder:
        tmp = Path(folder)
        out = prepare(tmp)
        files = sorted(p for p in out.rglob("*") if p.is_file())
        manifest = "".join(f"{digest(p.read_bytes())} {p.relative_to(out)}\n" for p in files)
        key = "0x" + digest(manifest.encode())[:32]
        print(key, len(files), "files", sum(p.stat().st_size for p in files), "bytes", flush=True)
        (tmp / "consumer.bend").write_text(
            'import Base\nimport ./release/Bwf.bend as Bwf\nimport ./release/Html.bend as Html\n'
            'def main() -> String:\n  Html.escape("<BWF>")\n')
        for suffix in ("js", "c"):
            subprocess.run([BEND, tmp / "consumer.bend", "-o", tmp / ("check." + suffix)], cwd=out, check=True)
        if args.install:
            dst = args.install / key
            if not dst.exists():
                args.install.mkdir(parents=True, exist_ok=True)
                with tempfile.TemporaryDirectory(dir=args.install) as stage:
                    copy = Path(stage) / key
                    shutil.copytree(out, copy)
                    (copy / "manifest").write_text(manifest)
                    copy.rename(dst)
        if args.publish:
            subprocess.run([BEND, "Bwf.bend", "--publish", *([args.name] if args.name else [])],
                           cwd=out, check=True)


if __name__ == "__main__":
    main()
