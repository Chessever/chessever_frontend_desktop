"""Serve Flutter web with the local ChessEver API relays and optional live reload."""

import os
import re
import shutil
import subprocess
from argparse import ArgumentParser
from functools import partial
from http.client import HTTPConnection
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event, Thread
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, parse_qsl, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener, urlopen

EVENT_APIS = {
    '/api/events/directory',
    '/api/events/detail',
    '/api/events/resolve',
}

RANKINGS_PATH = re.compile(
    r'/_rankings(/api/chess-players/(federations|search|memorial|player/[1-9][0-9]{0,15}/editorial|category/[a-z0-9-]{1,64}|country/[A-Z]{3}(?:/(?:overview|news))?))'
)
CREATORS_PATH = re.compile(r'/_rankings(/watch/creators(?:/language/[a-z]+(?:-[a-z]+){0,4})?)')
RANKINGS_QUERY_KEYS = {
    'federations': (),
    'memorial': (),
    'player': (),
    'search': ('q',),
    'category': ('scope', 'cursor', 'limit'),
    'country': ('list', 'scope', 'cursor'),
}
MAX_RANKINGS_BYTES = 1024 * 1024
REPO = Path(__file__).resolve().parents[1]
REVISION_PATH = '/__preview/revision'


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


LOCAL_EVENTS_FETCH = b"""<script>
(() => {
  const paths = new Set(['/api/events/directory', '/api/events/detail', '/api/events/resolve']);
  const fetchOriginal = window.fetch.bind(window);
  window.fetch = (input, options) => {
    const target = new URL(input instanceof Request ? input.url : input, location.href);
    const method = options?.method ?? (input instanceof Request ? input.method : 'GET');
    if (method.toUpperCase() !== 'GET' || target.origin !== 'https://chessever.com' || !paths.has(target.pathname)) {
      return fetchOriginal(input, options);
    }
    const local = new URL(target.pathname + target.search, location.origin);
    return fetchOriginal(input instanceof Request ? new Request(local, input) : local, options);
  };
})();
</script>
"""


def live_reload_script(revision):
    return f"""<script>
async function checkPreviewRevision() {{
  try {{
    const response = await fetch('{REVISION_PATH}', {{cache: 'no-store'}});
    if (response.ok && (await response.text()) !== '{revision}') {{
      location.reload();
      return;
    }}
  }} catch {{}}
  setTimeout(checkPreviewRevision, 1000);
}}
setTimeout(checkPreviewRevision, 1000);
</script>
""".encode()


def source_snapshot(config):
    paths = [config, REPO / 'pubspec.yaml']
    for directory in ('lib', 'web'):
        paths.extend((REPO / directory).rglob('*'))
    snapshot = {}
    for path in paths:
        try:
            if path.is_file():
                snapshot[path] = path.stat().st_mtime_ns
        except FileNotFoundError:
            # Editors can replace files atomically while a scan is in progress.
            pass
    return snapshot


class LivePreview:
    def __init__(self, root, config):
        self.current = (root, 0)
        self.config = config
        self.stop = Event()

    def watch(self, output):
        snapshot = None
        while not self.stop.is_set():
            changed = source_snapshot(self.config)
            if changed == snapshot:
                self.stop.wait(0.75)
                continue
            if snapshot is None:
                print('Building Flutter web from the current checkout…', flush=True)
            else:
                print('Source changed. Rebuilding Flutter web…', flush=True)
            snapshot = changed
            _, revision = self.current
            # Flutter writes to the inactive directory while every request
            # continues to use the last complete build.
            staged = output / str((revision + 1) % 2)
            if staged.exists():
                shutil.rmtree(staged)
            with subprocess.Popen(
                ['scripts/with_flutter.sh', 'bash', 'scripts/build_web.sh', '--no-pub'],
                cwd=REPO,
                env={**os.environ, 'WEB_PUBLIC_CONFIG': str(self.config),
                     'WEB_BUILD_OUTPUT': str(staged)},
            ) as build:
                while build.poll() is None:
                    if self.stop.wait(0.25):
                        build.terminate()
                        return
                if build.returncode:
                    print('Build failed. Still serving the previous build.', flush=True)
                    continue
            self.current = (staged, revision + 1)
            print('Build ready. Reloading the browser.', flush=True)


class PreviewHandler(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map,
                      '.wasm': 'application/wasm', '.mjs': 'text/javascript'}

    def __init__(self, *args, website_port, rankings_port, events_worker_port,
                 live_preview=None, **kwargs):
        self.website_port = website_port
        self.rankings_port = rankings_port
        self.events_worker_port = events_worker_port
        self.live_preview = live_preview
        super().__init__(*args, **kwargs)

    def parse_request(self):
        if self.live_preview:
            root, self.revision = self.live_preview.current
            self.directory = str(root)
        return super().parse_request()

    def log_request(self, code='-', size='-'):
        if getattr(self, 'path', None) != REVISION_PATH:
            super().log_request(code, size)

    def _legacy_event_redirect(self):
        path = urlsplit(self.path).path.rstrip('/')
        if path.split('/')[1:2] not in [['broadcast'], ['broadcasts'], ['calendar'], ['event']]:
            return False
        edge = HTTPConnection('127.0.0.1', self.events_worker_port, timeout=6)
        try:
            edge.request(self.command, self.path)
            response = edge.getresponse()
            location = response.getheader('Location')
            if response.status != 307 or not location:
                return False
            self.send_response(307)
            self.send_header('Location', location)
            self.send_header('Content-Length', '0')
            self.end_headers()
            return True
        except OSError:
            return False
        finally:
            edge.close()

    def do_HEAD(self):
        target = urlsplit(self.path)
        if target.path.startswith('/_rankings/'):
            return self._forward_rankings(target)
        if not self._legacy_event_redirect():
            super().do_HEAD()

    def do_POST(self):
        if self.path != '/api/gift/checkout':
            return self.send_error(404)
        if self.headers.get('Origin') != 'http://' + self.headers.get('Host', ''):
            return self.send_error(403)
        if self.headers.get_content_type() != 'application/json':
            return self.send_error(415)
        size = self.headers.get('Content-Length', '')
        if not size.isascii() or not size.isdecimal() or len(size) > 4 or not 0 < int(size) <= 8192:
            return self.send_error(413)
        headers = {'Content-Type': 'application/json', 'Accept': 'application/json'}
        if self.headers.get('Authorization'):
            headers['Authorization'] = self.headers['Authorization']
        data = self.rfile.read(int(size))
        request = Request(
            f'http://127.0.0.1:{self.website_port}{self.path}',
            data=data, headers=headers, method='POST',
        )
        try:
            try:
                upstream = build_opener(NoRedirect()).open(request, timeout=20)
            except HTTPError as error:
                upstream = error
            with upstream:
                status = upstream.code
                content_type = upstream.headers.get_content_type()
                body = upstream.read(8193)
        except (URLError, OSError):
            return self._send_json(502, b'{"error":"gift_unreachable"}')
        if content_type != 'application/json' or 300 <= status < 400 or len(body) > 8192:
            return self._send_json(502, b'{"error":"gift_unreachable"}')
        self._send_json(status, body)

    def do_GET(self):
        if self.live_preview and self.path == REVISION_PATH:
            body = str(self.revision).encode()
            self.send_response(200)
            self.send_header('Content-Type', 'text/plain')
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self._legacy_event_redirect():
            return
        target = urlsplit(self.path)
        if target.path.startswith('/_rankings/'):
            return self._forward_rankings(target)
        if target.path.startswith('/_broadcast/'):
            return self._forward_video_streams(target)
        if target.path in EVENT_APIS:
            return self._forward_events(target)
        if target.path == '/_img':
            return self._forward_artwork(target)

        is_page = (target.path in ('/', '/index.html')
                   or ('text/html' in self.headers.get('Accept', '')
                       and not Path(target.path).suffix
                       and not Path(self.translate_path(target.path)).exists()))
        if not is_page:
            return super().do_GET()

        index = (Path(self.directory) / 'index.html').read_bytes()
        scripts = LOCAL_EVENTS_FETCH
        if self.live_preview:
            scripts += live_reload_script(self.revision)
        response = index.replace(b'</head>', scripts + b'</head>', 1)
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8')
        self.send_header('Content-Length', str(len(response)))
        self.end_headers()
        self.wfile.write(response)

    def _forward_artwork(self, target):
        raw = parse_qs(target.query).get('u', [''])[0]
        image = urlsplit(raw)
        allowed = (image.scheme == 'https' and image.netloc == 'chessever.com'
                   and image.path.startswith(('/events/', '/images/'))
                   and all(part not in ('.', '..') for part in image.path.split('/'))
                   and Path(image.path).suffix.lower() in {'.png', '.jpg', '.jpeg', '.svg', '.webp', '.avif'})
        if not allowed:
            return self.send_error(404)
        try:
            with urlopen(f'http://127.0.0.1:{self.website_port}{image.path}', timeout=8) as upstream:
                content_type = upstream.headers.get_content_type()
                if not content_type.startswith('image/'):
                    return self.send_error(404)
                body = upstream.read(8 * 1024 * 1024 + 1)
        except (HTTPError, URLError, TimeoutError):
            return self.send_error(404)
        if len(body) > 8 * 1024 * 1024:
            return self.send_error(413)
        self.send_response(200)
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _forward_video_streams(self, target):
        if target.path == '/_broadcast/api/broadcast/watch-index':
            if not re.fullmatch(r'after=[0-9]{1,15}', target.query):
                return self.send_error(400)
            destination = '/api/broadcast/watch-index?' + target.query
            timeout = 25
        else:
            match = re.fullmatch(
                r'/_broadcast(/api/broadcast/(?:'
                r'(?:round/)?[A-Za-z0-9_-]{1,64}/video-streams|'
                r'watch/(?:group|tour|round)/[A-Za-z0-9_-]{1,200}))',
                target.path,
            )
            if target.query or not match:
                return self.send_error(404)
            destination = match[1]
            timeout = 10

        request = Request('https://api.broadcast.chessever.com' + destination,
                          headers={'Accept': 'application/json'})
        try:
            with build_opener(NoRedirect()).open(request, timeout=timeout) as response:
                body = response.read(512 * 1024 + 1)
            if len(body) > 512 * 1024:
                return self.send_error(502)
        except (HTTPError, URLError, TimeoutError):
            return self.send_error(502)
        self.send_response(200)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _forward_events(self, target):
        url = f'http://127.0.0.1:{self.website_port}{target.path}'
        if target.query:
            url += '?' + target.query
        try:
            with urlopen(url, timeout=25) as upstream:
                status, body = upstream.status, upstream.read()
        except HTTPError as error:
            with error:
                status, body = error.code, error.read()
        except (URLError, TimeoutError):
            status, body = 503, b'{"error":"The localhost Events API is temporarily unavailable"}'

        self._send_json(status, body)

    def _forward_rankings(self, target):
        if target.path == '/_rankings/watch' and not target.query:
            return self._forward_watch_page('/watch')
        creators = CREATORS_PATH.fullmatch(target.path)
        if creators and len(creators[1]) <= 96:
            query = {}
            for key, value in parse_qsl(target.query, keep_blank_values=True):
                if key not in ('q', 'gender', 'activity'):
                    return self.send_error(404)
                if (key in query or (key == 'q' and (len(value) > 160 or re.search(r'[\x00-\x1f]', value)))
                        or (key == 'gender' and value not in ('women', 'men'))
                        or (key == 'activity' and value != 'all')):
                    return self.send_error(400)
                query[key] = value
            suffix = '?' + urlencode(query) if query else ''
            return self._forward_watch_page(creators[1] + suffix)
        match = RANKINGS_PATH.fullmatch(target.path)
        if not match:
            return self.send_error(404)

        path, route = match.groups()
        supplied = parse_qs(target.query, keep_blank_values=True)
        query = {}
        if route.endswith('/news'):
            allowed = ('page',)
        elif route.endswith('/overview'):
            allowed = ('list', 'scope')
        else:
            allowed = RANKINGS_QUERY_KEYS[route.split('/')[0]]
        for key in allowed:
            if key in supplied:
                value = supplied[key][0]
                if len(value) > (512 if key == 'cursor' else 160):
                    return self.send_error(400)
                query[key] = value

        url = f'http://127.0.0.1:{self.rankings_port}{path}'
        if query:
            url += '?' + urlencode(query)
        request = Request(url, method=self.command, headers={'Accept': 'application/json'})

        try:
            try:
                upstream = build_opener(NoRedirect()).open(request, timeout=10)
            except HTTPError as error:
                upstream = error
            with upstream:
                status = upstream.code
                content_type = upstream.headers.get_content_type()
                body = upstream.read(MAX_RANKINGS_BYTES + 1)
        except (URLError, OSError):
            return self._rankings_unavailable()

        if (content_type != 'application/json' or 300 <= status < 400
                or len(body) > MAX_RANKINGS_BYTES):
            return self._rankings_unavailable()
        self._send_json(status, body)

    def _forward_watch_page(self, path):
        maximum = 8 * 1024 * 1024
        for url, content_type, timeout in (
            (f'http://127.0.0.1:{self.rankings_port}{path}', 'text/html', 10),
            (f'https://app.chessever.com/_rankings{path}', 'text/plain', 15),
        ):
            request = Request(url, method=self.command, headers={'Accept': content_type})
            try:
                with build_opener(NoRedirect()).open(request, timeout=timeout) as upstream:
                    if upstream.status != 200 or upstream.headers.get_content_type() != content_type:
                        continue
                    body = upstream.read(maximum + 1)
            except (HTTPError, URLError, OSError):
                continue
            if len(body) <= maximum:
                break
        else:
            return self.send_error(502)
        self.send_response(200)
        self.send_header('Content-Type', 'text/plain; charset=utf-8')
        self.send_header('X-Content-Type-Options', 'nosniff')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(body)

    def _rankings_unavailable(self):
        self._send_json(502, b'{"error":"The local website Rankings API is unavailable"}')

    def _send_json(self, status, body):
        self.send_response(status)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        if self.path == '/api/gift/checkout':
            self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(body)

    def end_headers(self):
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Document-Isolation-Policy', 'isolate-and-credentialless')
        super().end_headers()


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('directory', nargs='?', type=Path,
                        default=REPO / 'build/web')
    parser.add_argument('port', nargs='?', type=int, default=3000)
    parser.add_argument('--website-port', type=int, default=3124)
    parser.add_argument('--rankings-port', type=int)
    parser.add_argument('--events-worker-port', type=int, default=3140)
    parser.add_argument('--watch', action='store_true',
                        help='build on startup and refresh browser tabs as sources change')
    args = parser.parse_args()
    root = args.directory.resolve()
    if not (root / 'index.html').is_file():
        parser.error(f'No existing web build at {root}')

    live_preview = None
    if args.watch:
        config = (REPO / os.environ.get('WEB_PUBLIC_CONFIG', '.env.web')).resolve()
        if not config.is_file():
            parser.error(f'No web build configuration at {config}')
        live_preview = LivePreview(root, config)

    handler = partial(
        PreviewHandler,
        directory=str(root),
        website_port=args.website_port,
        rankings_port=args.rankings_port or args.website_port,
        events_worker_port=args.events_worker_port,
        live_preview=live_preview,
    )
    with (ThreadingHTTPServer(('127.0.0.1', args.port), handler) as server,
          TemporaryDirectory(prefix='chessever-web-watch-') as output):
        print(f'ChessEver preview at http://localhost:{args.port}', flush=True)
        if live_preview:
            watcher = Thread(target=live_preview.watch, args=(Path(output),))
            watcher.start()
            print('Watching lib/ and web/ for changes.', flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            if live_preview:
                live_preview.stop.set()
                watcher.join()


if __name__ == '__main__':
    main()
