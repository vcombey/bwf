"""Build a relocatable, offline BWF CLI bundle for the current platform."""
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
BEND = '2.0.41'
BUN = '1.4.1'
VERSION = (ROOT / 'templates/application/.bwf-project').read_text().split('version=')[1].strip()
PACKAGE = 'bend-web-framework@0.1.1.0'
IDENTITY = '0x990b7e5cd2245e914e209c90a6bf1234'
SYSTEM = platform.system().lower()
ARCH = {'arm64':'arm64', 'aarch64':'arm64', 'x86_64':'x64'}[platform.machine()]
NAME = f'bwf-{VERSION}-{SYSTEM}-{ARCH}'

def run(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()

def copy(src, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    if src.is_dir():
        shutil.copytree(src, dest, symlinks=True, ignore=shutil.ignore_patterns(
            '.DS_Store', '__pycache__', '.env', '.npmrc', '*.orig'))
    else:
        shutil.copy2(src, dest)

def toolchains(out):
    compiler = Path(run('scripts/install-bend', ROOT))
    overlay = Path(run('scripts/bend-tool', 'Dialect', 'bun-base', compiler, BEND))
    for binary in (compiler, overlay):
        source = binary.parents[1]
        dest = out / '.bwf/toolchains' / source.name
        checker = Path(run('scripts/bend-tool','Dialect','checker',binary,ROOT/'scripts/bend-dev-checker.patch',BEND))
        copy(source/'bend2', dest/'bend2')
        copy(checker, dest/checker.name)
        if binary == compiler:
            copy(binary, dest/'bin/bend')
        else:
            (dest/'bin').mkdir()
            os.link(out/'.bwf/toolchains'/BEND/'bin/bend', dest/'bin/bend')
    cache = ROOT/'.bwf/bend-lib'
    marker = Path('names')/PACKAGE
    if not (cache/marker).exists() or not (cache/IDENTITY/'Url.bend').exists():
        for attempt in range(3):
            result = subprocess.run([compiler,'templates/application/Env.bend','--check-only'], cwd=ROOT,
                                    env=dict(os.environ, BEND_LIB=str(cache), BUN_CONFIG_MAX_HTTP_REQUESTS='8'),
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            print(result.stdout, file=sys.stderr)
            if result.returncode == 0:
                break
            if attempt == 2 or 'a file at https://hub.bend-lang.com/' not in result.stdout:
                result.check_returncode()
    bundle_package(cache, marker, out/'.bwf/bend-lib')

def bundle_package(cache, marker, dest):
    if (cache/marker).read_text().strip() != IDENTITY:
        raise ValueError('Unexpected BendHub release')
    # Bend checks the manifest but only caches its files. Reconstruct the
    # publisher's sorted manifest from the actual bytes going into the bundle.
    source = cache/IDENTITY
    rows = []
    for file in sorted(source.rglob('*')):
        if not file.is_file() or file == source/'manifest':
            continue
        path = file.relative_to(source)
        target = dest/IDENTITY/path
        copy(file, target)
        rows.append(f'{hashlib.sha256(target.read_bytes()).hexdigest()} {path}\n')
    manifest = ''.join(rows).encode()
    if '0x'+hashlib.sha256(manifest).hexdigest()[:32] != IDENTITY:
        raise ValueError('Unexpected BendHub manifest')
    (dest/IDENTITY/'manifest').write_bytes(manifest)
    copy(cache/marker, dest/marker)

def bundle(out):
    if run('bun','--version') != BUN:
        raise ValueError(f'Use Bun {BUN} to build the release')
    for file in ('scripts','src','libs','templates','package.json','package-lock.json','node_modules','LICENSE'):
        copy(ROOT/file, out/file)
    runtime = out/'runtime'
    runtime.mkdir()
    copy(Path(shutil.which('bun')).resolve(), runtime/'bun')
    (runtime/'node').symlink_to('bun')
    yaml = Path(run('brew','--prefix','libyaml'))/'lib/libyaml.dylib' if SYSTEM=='darwin' else Path(run('cc','-print-file-name=libyaml.so'))
    copy(yaml.resolve(), runtime/'libyaml')
    license_path = yaml.resolve().parents[1]/'License' if SYSTEM=='darwin' else Path('/usr/share/doc/libyaml-0-2/copyright')
    copy(license_path, runtime/'libyaml-LICENSE')
    toolchains(out)
    for main in sorted((ROOT/'scripts').glob('*/Main.bend')):
        tool = main.parent.name
        copy(Path(run('scripts/bend-tool',tool,'--binary')), runtime/'tools'/tool)
    flags = ['-undefined','dynamic_lookup'] if SYSTEM=='darwin' else ['-ldl']
    run('clang','-std=gnu11','-O2','-shared','-fPIC','-pthread','-I','node_modules/node-api-headers/include',
        'scripts/bun/effects.c',*flags,'-o',runtime/'effects.node')
    header = out.parent/'installer.h'
    header.write_text('static char installer[] = '+json.dumps((ROOT/'scripts/install').read_text())+';\n')
    run('cc','-Os','-I',out.parent,f'-DVERSION="{VERSION}"','scripts/launcher.c','-o',runtime/'bwf')

def main():
    dest = ROOT/'build/release'
    dest.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest) as tmp:
        folder = Path(tmp)/'bundle'
        folder.mkdir()
        bundle(folder)
        archive = dest/(NAME+'.tar.gz')
        with tarfile.open(Path(tmp)/archive.name,'w:gz',compresslevel=3) as tar:
            tar.add(folder, arcname='.')
        (Path(tmp)/archive.name).replace(archive)
        for path in (archive, copy_launcher(folder,dest)):
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            path.with_suffix(path.suffix+'.sha256').write_text(f'{digest}  {path.name}\n')
        (dest/'cli-version').write_text(VERSION+'\n')
        print(archive)

def copy_launcher(folder, dest):
    binary = dest/NAME
    copy(folder/'runtime/bwf',binary)
    return binary

if __name__ == '__main__':
    main()
