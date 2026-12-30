#!/usr/bin/env bash
# Builds the website served at chessever.com (lib/web/web_main.dart)
# into build/web. Deploy it with scripts/deploy_web.sh.
#
# WEB_PUBLIC_CONFIG names a Dart define file (.json or .env). Everything in it
# is compiled into public JavaScript and Wasm, so only values designed to be
# public are accepted.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"
: "${WEB_PUBLIC_CONFIG:?Set WEB_PUBLIC_CONFIG to an allowlisted Dart define file (.json or .env)}"
web_output="${WEB_BUILD_OUTPUT:-build/web}"

python3 - <<'PY'
import json, os
from pathlib import Path
allowed = {'SUPABASE_URL', 'SUPABASE_ANON_KEY', 'GAMEBASE_PROXY_BASE',
           'CHESSEVER_CLOUDFLARE_API_BASE', 'ANALYSIS_API_BASE',
           'BROADCAST_API_BASE', 'BILLING_API_BASE',
           # A Sentry DSN only accepts events and ships in every desktop build.
           'SENTRY_FLUTTER',
           # Kill switch: true ships without window.chessconnectAdapter.
           'CHESSCONNECT_ADAPTER_DISABLED'}
path = Path(os.environ['WEB_PUBLIC_CONFIG'])
text = path.read_text()
if path.suffix == '.json':
    keys = set(json.loads(text))
else:
    keys = {line.split('=', 1)[0].strip() for line in text.splitlines()
            if '=' in line and not line.lstrip().startswith('#')}
extra = sorted(keys - allowed)
if extra:
    raise SystemExit(f'Web build configuration has non-public keys: {extra}')
missing = sorted({'SUPABASE_URL', 'SUPABASE_ANON_KEY'} - keys)
if missing:
    raise SystemExit(f'Web build configuration is missing: {missing}')
PY

# Ship the small public cards with the website. This optional input can be
# unavailable during a rating import. In that case keep the live preloads.
rank_dir="$(mktemp -d)"
rank_file="$rank_dir/rankings.json"
trap 'rm -f "$rank_file"; rmdir "$rank_dir"' EXIT
if ! node scripts/rankings_snapshot.mjs "$rank_file" || [[ ! -s "$rank_file" ]]; then
  echo 'Rankings snapshot unavailable. Using live rankings.'
  printf '{}\n' > "$rank_file"
fi

# dartchess needs 64-bit integers, so the app only runs as Wasm. Flutter still
# emits a JavaScript build; web/flutter_bootstrap.js never selects it and shows
# an HTML unsupported-browser notice instead.
# Extra flags (e.g. --no-strip-wasm for readable stack traces) pass through.
# Icon fonts are tree-shaken to the glyphs the app uses (MaterialIcons and
# lucide ship ~830 KB whole, all downloaded before the first frame). Flutter
# 3.47's Wasm shaking dropped glyphs of the signed-in UI; checked again on
# Flutter 3.51 against the signed-in screens before turning it back on.
# After a Flutter upgrade, look over the signed-in screens again for blank
# icons; a dynamic (non-const) IconData fails the build instead.
# --web-content-hash puts a content hash in the name of main.dart.* and of
# every file under assets/, and lists them in precache_manifest.json.
# web_worker/index.js serves those names as immutable, so a returning browser
# starts the app without a single revalidation request; everything else
# (index.html, flutter_bootstrap.js, version.json, the web/ copies) keeps
# Workers' default revalidate-every-time caching, so a deploy is picked up on
# the next load.
# WEB_BUILD_TIME tells an open tab how old its build is
# (lib/web/web_release_watcher.dart).
flutter build web --wasm --release --web-content-hash \
  -t lib/web/web_main.dart \
  --dart-define=WEB_BUILD_TIME="$(date +%s)" \
  --dart-define-from-file="$WEB_PUBLIC_CONFIG" \
  --dart-define-from-file="$rank_file" \
  --output="$web_output" \
  "$@"

# Post-processing. Every file left under assets/ must carry the hash of its
# own final content: web_worker/index.js serves hashed names as immutable for
# a year, so a name reused for different bytes would stay stale in browsers.
#  1. The desktop Stockfish binaries are bundled assets that never run in a
#     browser, and each exceeds the 25 MiB per-file limit for Workers assets.
#  2. The web engine downloads every font in FontManifest before it draws the
#     first frame, so each listed file is startup cost. forui ships nine
#     static Inter weights and the web theme uses Inter
#     (lib/desktop/desktop_app.dart). Nothing in lib/, chessground or forui
#     asks for w100-w300; a request for one would resolve to the nearest
#     weight kept. Dropping Thin, ExtraLight and Light saves ~0.9 MB.
#  3. The notation glyphs that Inter lacks are bundled for the web only, from
#     web/notation-fonts/, under hashed names in assets/notation-fonts/.
#  4. The edited FontManifest is renamed to the hash of its new content, and
#     the build config (inlined into index.html, and in flutter_bootstrap.js)
#     and precache_manifest.json are pointed at it.
#  5. A few package files are loaded by their plain path rather than through
#     Flutter's asset manager, so a file is written under that name (see
#     loaded_by_name). The Worker keeps default caching for unhashed names.
#     The only one, RevenueCat's web SDK, is never called in the browser, so
#     that name gets a one-line stub rather than the 966 KB bundle.
#  6. index.html gets a preload per remaining font. The engine only fetches
#     them after main.dart.wasm has downloaded and compiled; preloaded, they
#     download alongside it. The engine fetches 'assets/<asset>' with a plain
#     fetch(), which an `as="fetch" crossorigin` preload matches exactly.
#  7. The 3D iframe loads its dependencies by relative URL. Give the bundle
#     a versioned directory while keeping its internal filenames intact.
python3 - "$web_output" "$rank_file" <<'PY'
import hashlib
import json
import re
import shutil
import sys
from pathlib import Path
from urllib.parse import quote

web = Path(sys.argv[1])
precache_path = web / 'precache_manifest.json'
precache = json.loads(precache_path.read_text())


def content_hash(data):
    return hashlib.sha256(data).hexdigest()[:8]


def drop_entries(predicate):
    precache['entries'] = [e for e in precache['entries']
                           if not predicate(e['url'])]


def add_entry(url, data):
    precache['entries'].append({'url': url, 'hash': content_hash(data),
                                'size': len(data), 'urlHashed': True})


# 1. Desktop engine binaries.
shutil.rmtree(web / 'assets' / 'assets' / 'engine', ignore_errors=True)
drop_entries(lambda url: url.startswith('assets/assets/engine/'))

# 2. Unused Inter weights.
manifests = sorted((web / 'assets').glob('FontManifest.*.json'))
if len(manifests) != 1:
    raise SystemExit(f'Expected one hashed FontManifest, found {manifests}; '
                     'was the build run with --web-content-hash?')
old_manifest = manifests[0]
manifest = json.loads(old_manifest.read_text())

unused_inter = re.compile(r'^Inter-(Thin|ExtraLight|Light)\.[0-9a-f]{8}\.ttf$')
dropped = []
for family in manifest:
    if family['family'] != 'packages/forui/Inter':
        continue
    kept = []
    for font in family['fonts']:
        if unused_inter.match(Path(font['asset']).name):
            dropped.append(font['asset'])
        else:
            kept.append(font)
    family['fonts'] = kept
if len(dropped) != 3:
    raise SystemExit('Expected to drop Inter Thin, ExtraLight and Light from '
                     f'forui Inter, dropped {dropped}; check {old_manifest.name}')
for asset in dropped:
    (web / 'assets' / asset).unlink()
dropped_urls = {f'assets/{asset}' for asset in dropped}
drop_entries(lambda url: url in dropped_urls)

# 3. Notation fonts.
for family, filename in (('Noto Sans Math', 'NotoSansMath-Notation.ttf'),
                         ('Noto Sans Symbols 2', 'NotoSansSymbols2-Notation.ttf')):
    source = web / 'notation-fonts' / filename
    data = source.read_bytes()
    stem, suffix = filename.rsplit('.', 1)
    asset = f'notation-fonts/{stem}.{content_hash(data)}.{suffix}'
    target = web / 'assets' / asset
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(source, target)
    drop_entries(lambda url, f=filename: url == f'notation-fonts/{f}')
    add_entry(f'assets/{asset}', data)
    manifest.append({'family': family, 'fonts': [{'asset': asset}]})

# 4. The edited FontManifest, named for its own content.
data = json.dumps(manifest, separators=(',', ':')).encode()
new_manifest = web / 'assets' / f'FontManifest.{content_hash(data)}.json'
old_manifest.unlink()
new_manifest.write_bytes(data)
drop_entries(lambda url: url == f'assets/{old_manifest.name}')
add_entry(f'assets/{new_manifest.name}', data)
for name in ('index.html', 'flutter_bootstrap.js'):
    path = web / name
    text = path.read_text()
    if f'"{old_manifest.name}"' not in text:
        raise SystemExit(f'{name} does not name {old_manifest.name}')
    path.write_text(text.replace(f'"{old_manifest.name}"',
                                 f'"{new_manifest.name}"'))

# 5. Files loaded by their plain path. purchases_flutter's web plugin adds
# <script src="assets/packages/purchases_flutter/assets/web/
# purchases_js_hybrid_mappings.js"> itself (purchases_flutter_web.dart) on
# every page load, from its registrant, before main(). The web build never
# calls RevenueCat: every Purchases call goes through MacAppStoreBilling,
# which refuses unless isMacAppStore, and that is always false in a browser
# (web billing is Stripe). So the plain name gets a stub instead of the
# 966 KB SDK bundle (~194 KB brotli, ~12 ms to parse and run on a fast Mac):
# the plugin only waits for the script's 'load' event, which the stub fires.
loaded_by_name = {
    'packages/purchases_flutter/assets/web/purchases_js_hybrid_mappings.js':
        b'/* RevenueCat is not used in the browser build (scripts/build_web.sh). */\n',
}
for asset, stub in loaded_by_name.items():
    plain = web / 'assets' / asset
    stem, suffix = plain.name.rsplit('.', 1)
    hashed = sorted(plain.parent.glob(f'{stem}.*.{suffix}'))
    if len(hashed) != 1:
        raise SystemExit(f'Expected one hashed copy of {asset}, found {hashed}')
    plain.write_bytes(stub)

# 5b. The database worker's engine. The app waits for the shared worker at
# every start, and the worker for its engine: under a hashed name the browser
# has it without asking. sqflite_sw.js names it, so the two always match. The
# worker itself must keep its name: tabs with differently named workers each
# hold their own copy of the reader's database and overwrite each other.
# A browser may start a worker that is a day old, so the engines of earlier
# versions (web/sqlite/) are there under their hashed names too. The plain
# sqlite3.wasm stays for tabs opened before engines had hashed names.
for path in [web / 'sqlite3.wasm', *sorted((web / 'sqlite').glob('*.wasm'))]:
    engine = path.read_bytes()
    engine_name = f'assets/sqlite3.{content_hash(engine)}.wasm'
    (web / engine_name).write_bytes(engine)
    if path.parent == web:
        worker = (web / 'sqflite_sw.js').read_text()
        if '"sqlite3.wasm"' not in worker:
            raise SystemExit('sqflite_sw.js no longer names "sqlite3.wasm"')
        (web / 'sqflite_sw.js').write_text(
            worker.replace('"sqlite3.wasm"', json.dumps(engine_name)))

# 6a. Entry preloads. flutter.js fetches main.dart.<hash>.wasm with a plain
# fetch() (CORS mode, same-origin credentials) and import()s the .mjs, both
# resolved against document.baseURI; `as="fetch" crossorigin` and
# modulepreload match those requests exactly, so nothing downloads twice.
# Share the compiled entry's actual feature check. WasmGC by itself is
# insufficient for current Dart builds, in particular on older WebKit. A
# browser without SharedWorker opens the app database on the main thread
# (lib/web/web_boot.dart), which fetches the SQLite wasm with a plain fetch()
# too; preload it there alongside the app.
def single(pattern):
    found = sorted(web.glob(pattern))
    if len(found) != 1:
        raise SystemExit(f'Expected one {pattern}, found {found}')
    return found[0].name
entry_wasm = single('main.dart.*.wasm')
entry_mjs = single('main.dart.*.mjs')
sqlite_asset = re.search(r"_wasmAsset = '([^']+)'",
                         Path('lib/web/shims/local_sqlite_web.dart').read_text())
if not sqlite_asset or not (web / sqlite_asset.group(1)).is_file():
    raise SystemExit('lib/web/shims/local_sqlite_web.dart names no SQLite '
                     'wasm present in the build')
bootstrap = (web / 'flutter_bootstrap.js').read_text()
checks = re.findall(r'^_flutter\.supportsDart2Wasm = (.+);$', bootstrap, re.M)
if len(checks) != 1 or 'WebAssembly.validate(' not in checks[0]:
    # If a future SDK changes its probe, skip these speculative downloads.
    # The actual app still uses the SDK's own build selection below.
    print('No Dart feature check found. Skipping Flutter preloads.', file=sys.stderr)
    checks = ['false']
# 6b. The renderer. flutter.js import()s <base>/skwasm.js (or skwasm_heavy.js)
# and fetch()es its .wasm only once flutter_bootstrap.js runs at the end of
# the body. The base is www.gstatic.com/flutter-canvaskit/<engineRevision>
# (no canvasKitBaseUrl or useLocalCanvasKit here), and the variant follows
# flutter.js's own rule: a Blink browser with ImageDecoder, v8BreakIterator
# and Intl.Segmenter takes the light "skwasm", every other one "skwasm_heavy"
# (enableWimp is not set). modulepreload (CORS, same-origin credentials) and
# a fetch preload with crossorigin="anonymous" match import() and fetch()
# exactly. A wrong guess only costs bytes; it is never used in place of the
# real request.
# Read the generated build config itself: the built flutter_bootstrap.js
# also inlines flutter.js, whose source names every one of these options.
# The loader options live in the project's own web/flutter_bootstrap.js.
config_json = re.search(r'^_flutter\.buildConfig = (\{.*\});$', bootstrap, re.M)
try:
    build_config = json.loads(config_json.group(1)) if config_json else {}
except ValueError:
    build_config = {}
revision = build_config.get('engineRevision')
loader_options = Path('web/flutter_bootstrap.js').read_text()
if isinstance(revision, str) and re.fullmatch('[0-9a-f]{40}', revision) and \
        any(b.get('renderer') == 'skwasm' for b in build_config.get('builds', [])) and \
        not build_config.get('useLocalCanvasKit') and \
        not re.search(r'canvasKitBaseUrl|enableWimp', loader_options):
    skwasm_base = 'https://www.gstatic.com/flutter-canvaskit/' + revision
    skwasm_preload = f"""
      var light = navigator.vendor === "Google Inc." || navigator.userAgent.indexOf("Edg/") !== -1;
      light = light && typeof ImageDecoder !== "undefined" &&
        typeof Intl.v8BreakIterator !== "undefined" && typeof Intl.Segmenter !== "undefined";
      var renderer = "{skwasm_base}/" + (light ? "skwasm" : "skwasm_heavy");
      link("modulepreload", renderer + ".js");
      link("preload", renderer + ".wasm", true);"""
else:
    print('No skwasm engine revision in the build config. Skipping the '
          'renderer preload.', file=sys.stderr)
    skwasm_preload = ''
entry_script = f"""<script>
    (function () {{
      try {{
        if (!({checks[0]})) return;
        // Only speculate for browser engines this SDK currently accepts.
        // Flutter still selects the actual build and checks WebGL itself.
        if (navigator.vendor !== "Google Inc." && navigator.vendor !== "Apple Computer, Inc." &&
            navigator.userAgent.indexOf("Edg/") === -1) {{
          var firefox = navigator.userAgent.match(/Firefox\\/([0-9]+)/);
          if (navigator.vendor !== "" || !firefox || Number(firefox[1]) < 147) return;
        }}
      }} catch (e) {{ return; }}
      function link(rel, href, fetchLike) {{
        var el = document.createElement("link");
        el.rel = rel;
        el.href = href;
        if (fetchLike) {{
          el.as = "fetch";
          el.crossOrigin = "anonymous";
        }}
        document.head.appendChild(el);
      }}
      link("modulepreload", "{entry_mjs}");
      link("preload", "{entry_wasm}", true);
      if (!("SharedWorker" in window)) link("preload", "{sqlite_asset.group(1)}", true);{skwasm_preload}
    }})();
  </script>"""
entry_marker = '<!-- flutter-entry-preloads -->'
index = web / 'index.html'
html = index.read_text()
if html.count(entry_marker) != 1:
    raise SystemExit(f'{index} must contain {entry_marker} exactly once')
# The landing page can request the right country's data before Flutter
# starts, without a round trip or a second hand-maintained country table.
identities = Path('lib/desktop/rankings/federation_identities.dart').read_text(encoding='utf-8')
codes = dict(re.findall(r"'([a-z0-9-]+)':\s*\(\s*'([A-Z]{3})',", identities))
codes_marker = '{/* ranking-federation-codes */}'
if html.count(codes_marker) != 1 or codes.get('poland') != 'POL':
    raise SystemExit('Could not inline the ranking federation codes')
html = html.replace(codes_marker, json.dumps(codes, separators=(',', ':')))
# Share only availability with the preloader. The rows live in the Wasm
# app, which can also render them on in-app navigation and with storage off.
start = json.loads(json.loads(Path(sys.argv[2]).read_text()).get('CHESSEVER_RANKINGS_START', '{}'))
start_marker = '{/* ranking-start */}'
if html.count(start_marker) != 1:
    raise SystemExit('Missing rankings preload marker')
available = {slug: start['saved'] for slug in start.get('cards', {})
             if re.fullmatch('[a-z-]+', slug) and start.get('revision')}
html = html.replace(start_marker, json.dumps(available, separators=(',', ':')))
index.write_text(html.replace(entry_marker, entry_script))

# 6. Keep the font requests low priority and conditional on the same entry
# preload. Static link tags would start even on the unsupported page.
fonts = []
for family in manifest:
    for font in family['fonts']:
        fonts.append('assets/' + quote(font['asset'], safe="/:@!$&'()*+,;=-._~"))
font_script = f"""<script>
    if (document.head.querySelector('link[rel="preload"][href="{entry_wasm}"]')) {{
      {json.dumps(fonts)}.forEach(function (href) {{
        var el = document.createElement("link");
        el.rel = "preload";
        el.as = "fetch";
        el.crossOrigin = "anonymous";
        el.setAttribute("fetchpriority", "low");
        el.href = href;
        document.head.appendChild(el);
      }});
    }}
  </script>"""
marker = '<!-- flutter-font-preloads -->'
index = web / 'index.html'
html = index.read_text()
if html.count(marker) != 1:
    raise SystemExit(f'{index} must contain {marker} exactly once')
index.write_text(html.replace(marker, font_script))

# Resolve the same hashed chessground assets for the HTML boards. Relative
# CSS URLs work at the app root and under the /webapp/ mount.
pieces = web / 'assets/packages/chessground/assets/piece_sets/cburnett/2.0x'
rules = ''.join(
    f'#public-page-preview .chessboard .{piece.name.split(".")[0]} '
    f'{{ background-image: url("{piece.relative_to(web).as_posix()}"); }}\n'
    for piece in sorted(pieces.glob('*.webp')))
with (web / 'ssr.css').open('a') as css:
    css.write(rules)
# The phone's first screen of a game (web_worker/phone_screen.js) needs
# nothing else of ssr.css.
(web / 'pieces.css').write_text(rules)

# 7. The 3D renderer, seasonal models and tracking assets load on demand.
board_source = Path('assets/board_3d')
board_hash = hashlib.sha256()
for path in sorted(board_source.rglob('*')):
    relative = path.relative_to(board_source)
    if not path.is_file() or any(part.startswith('.') for part in relative.parts):
        continue
    board_hash.update(relative.as_posix().encode() + b'\0')
    board_hash.update(hashlib.sha256(path.read_bytes()).digest())
board_root = f'board-3d/{board_hash.hexdigest()[:16]}/'
shutil.copytree(board_source, web / board_root, ignore=shutil.ignore_patterns('.*'))
shutil.rmtree(web / 'assets' / 'assets' / 'board_3d')
drop_entries(lambda url: url.startswith('assets/assets/board_3d/'))
board_marker = '<!-- board-3d-root -->'
html = index.read_text()
if html.count(board_marker) != 1:
    raise SystemExit(f'{index} must contain {board_marker} exactly once')
index.write_text(html.replace(board_marker,
                              f'<meta name="chessever-board-3d-root" content="{board_root}">'))

# 8. The Events globe: its own files, fetched only when somebody opens it.
globe_source = Path('assets/events_globe')
globe_files = sorted(p for p in globe_source.iterdir()
                     if p.is_file() and not p.name.startswith('.'))
globe_hash = hashlib.sha256(b''.join(
    p.name.encode() + b'\0' + hashlib.sha256(p.read_bytes()).digest()
    for p in globe_files)).hexdigest()[:16]
globe_root = f'events-globe/{globe_hash}/'
(web / globe_root).mkdir(parents=True)
for path in globe_files:
    shutil.copy(path, web / globe_root / path.name)
if (web / 'assets' / 'assets' / 'events_globe').exists():
    raise SystemExit('The Events globe must stay out of the web asset list')
globe_marker = '<!-- events-globe-root -->'
html = index.read_text()
if html.count(globe_marker) != 1:
    raise SystemExit(f'{index} must contain {globe_marker} exactly once')
index.write_text(html.replace(globe_marker,
                              f'<meta name="chessever-events-globe-root" content="{globe_root}index.html">'))

# Never install monthly history data on visits to unrelated pages.
drop_entries(lambda url: url.startswith('rankings-history/'))
precache['entries'].sort(key=lambda e: e['url'])
precache_path.write_text(json.dumps(precache, indent=2) + '\n')

# Everything else under assets/ must be content-hashed (see
# web_worker/index.js).
plain_names = {f'assets/{asset}' for asset in loaded_by_name}
unhashed = [str(p.relative_to(web)) for p in (web / 'assets').rglob('*')
            if p.is_file() and str(p.relative_to(web)) not in plain_names
            and not re.search(r'\.[0-9a-f]{8}(\.[A-Za-z0-9]+)?$', p.name)]
if unhashed:
    raise SystemExit(f'Files under assets/ without a content hash: {unhashed}')
print(f'Fonts: dropped {len(dropped)} unused Inter weights, preloading '
      f'{len(fonts)}; {old_manifest.name} -> {new_manifest.name}')
PY

# Name the newest version every open tab should be told about at once.
python3 - "$web_output/version.json" <<'PY'
import json, re, sys
from pathlib import Path
lines = Path('scripts/web_important_version').read_text().splitlines()
marked = [line.strip() for line in lines if line.strip() and not line.startswith('#')]
if marked:
    if len(marked) != 1 or not re.fullmatch(r'\d+\.\d+\.\d+\+\d+', marked[0]):
        raise SystemExit(f'scripts/web_important_version is not one version+build: {marked}')
    path = Path(sys.argv[1])
    path.write_text(json.dumps({**json.loads(path.read_text()), 'important': marked[0]}))
PY

# Turn on the shader preparation if its list was recorded with this engine.
node scripts/shader_prep.mjs "$web_output"

# Offer Brotli for the immutable startup files through the asset Worker.
node scripts/precompress_web.mjs "$web_output"

# Independently cacheable opening guides. Keep them out of the app's startup
# and offline manifests. One release flag controls both the build and routing.
node openings/tools/release.mjs "$web_output"

echo "Built $web_output ($(du -sh "$web_output" | cut -f1))"
