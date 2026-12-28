# next.py <build> <next>: the same build with a later engine, as after an upgrade; the old one stays under its name.
import hashlib, json, re, shutil, sys
from pathlib import Path
a, b = Path(sys.argv[1]), Path(sys.argv[2]); shutil.copytree(a, b); h = lambda x: hashlib.sha256(x).hexdigest()[:8]
old = (b / 'sqlite3.wasm').read_bytes(); new = old + bytes([0, 5, 4, 110, 101, 120, 116]); assert (b / f'assets/sqlite3.{h(old)}.wasm').is_file()
(b / 'sqlite3.wasm').write_bytes(new); (b / f'assets/sqlite3.{h(new)}.wasm').write_bytes(new); w = (b / 'sqflite_sw.js').read_text(); assert h(old) in w; (b / 'sqflite_sw.js').write_text(w.replace(h(old), h(new)))
