#!/usr/bin/env python3
"""Put the pinned Leela and Maia files into the Microsoft Store package.

The website's Windows app downloads them on first use. The Store edition may
not: Microsoft checks the programs in the package, and Windows in S mode
refuses any other. Stockfish is already in the app's assets.
"""
from concurrent.futures import ThreadPoolExecutor
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile

root = Path(sys.argv[1]).resolve()
cache = Path(sys.argv[2]).resolve()
cache.mkdir(parents=True, exist_ok=True)

# Keep these pins aligned with lib/desktop/services/play/engine_catalog.dart.
LC0 = ('lc0.zip', 'https://github.com/LeelaChessZero/lc0/releases/download/v0.32.1/lc0-v0.32.1-windows-cpu-dnnl.zip',
       'b9cfcfbd3dabffbfd452f6e8e087c22273721bef48eba19640b6d92006c142f5')
WEIGHTS = ('weights.pb.gz', 'https://storage.lczero.org/files/networks-contrib/t1-256x10-distilled-swa-2432500.pb.gz',
           'bc27a6cae8ad36f2b9a80a6ad9dabb0d6fda25b1e7f481a79bc359e14f563406')
MAIA_SHA = '405bf76c15727dad8728b352c06a8f3c1b80fb2760e8d666b32485c63d75b856'
MAIA = ('maia3_simplified.onnx', f'https://chessever.com/updates/engines/maia3/{MAIA_SHA}/maia3_simplified.onnx', MAIA_SHA)


def fetch(name, url, digest):
    target = cache / name
    if not target.exists():
        subprocess.run(['curl', '--fail', '--location', '--silent', '--show-error', '--retry', '3',
                        '--output', str(target), url], check=True)
    if hashlib.sha256(target.read_bytes()).hexdigest() != digest:
        target.unlink()
        raise SystemExit(f'Checksum mismatch: {url}')
    return target


leela, maia = root / 'leela', root / 'maia'
for folder in (leela, maia):
    folder.mkdir(parents=True, exist_ok=True)
with ThreadPoolExecutor() as pool:
    archive, weights, model = pool.map(lambda pin: fetch(*pin), (LC0, WEIGHTS, MAIA))
with zipfile.ZipFile(archive) as package:
    for member in package.infolist():
        name = Path(member.filename).name
        # The archive brings a second, smaller network; the app uses WEIGHTS.
        if not member.is_dir() and not name.endswith('.pb.gz'):
            (leela / name).write_bytes(package.read(member))
if not (leela / 'lc0.exe').is_file():
    raise SystemExit('lc0.exe is missing from the Leela archive')
shutil.copyfile(weights, leela / WEIGHTS[0])
shutil.copyfile(model, maia / MAIA[0])
print('Leela files:', ', '.join(sorted(path.name for path in leela.iterdir())))
