"""Serve an existing Flutter web build with the local ChessEver API relays."""

import re
from argparse import ArgumentParser
from functools import partial
from http.client import HTTPConnection
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener, urlopen

EVENT_APIS = {
    '/api/events/directory',
    '/api/events/detail',
    '/api/events/resolve',
}

RANKINGS_PATH = re.compile(
    r'/_rankings(/api/chess-players/(federations|search|category/[a-z0-9-]{1,64}|country/[A-Z]{3}))'
)
RANKINGS_QUERY_KEYS = {
    'federations': (),
    'search': ('q',),
    'category': ('scope', 'cursor', 'limit'),
    'country': ('list', 'scope', 'cursor'),
}
MAX_RANKINGS_BYTES = 1024 * 1024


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


class PreviewHandler(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map,
                      '.wasm': 'application/wasm', '.mjs': 'text/javascript'}

    def __init__(self, *args, website_port, rankings_port, events_worker_port, **kwargs):
        self.website_port = website_port
        self.rankings_port = rankings_port
        self.events_worker_port = events_worker_port
        super().__init__(*args, **kwargs)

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

    def do_GET(self):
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
        response = index.replace(b'</head>', LOCAL_EVENTS_FETCH + b'</head>', 1)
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
        match = re.fullmatch(r'/_broadcast(/api/broadcast/(?:round/)?[A-Za-z0-9_-]{1,64}/video-streams)', target.path)
        if target.query or not match:
            return self.send_error(404)

        request = Request('https://api.broadcast.chessever.com' + match[1],
                          headers={'Accept': 'application/json'})
        try:
            with build_opener(NoRedirect()).open(request, timeout=10) as response:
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
        match = RANKINGS_PATH.fullmatch(target.path)
        if not match:
            return self.send_error(404)

        path, route = match.groups()
        supplied = parse_qs(target.query, keep_blank_values=True)
        query = {}
        for key in RANKINGS_QUERY_KEYS[route.split('/')[0]]:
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

    def _rankings_unavailable(self):
        self._send_json(502, b'{"error":"The local website Rankings API is unavailable"}')

    def _send_json(self, status, body):
        self.send_response(status)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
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
                        default=Path(__file__).resolve().parents[1] / 'build/web')
    parser.add_argument('port', nargs='?', type=int, default=3000)
    parser.add_argument('--website-port', type=int, default=3124)
    parser.add_argument('--rankings-port', type=int)
    parser.add_argument('--events-worker-port', type=int, default=3140)
    args = parser.parse_args()
    root = args.directory.resolve()
    if not (root / 'index.html').is_file():
        parser.error(f'No existing web build at {root}')

    handler = partial(
        PreviewHandler,
        directory=str(root),
        website_port=args.website_port,
        rankings_port=args.rankings_port or args.website_port,
        events_worker_port=args.events_worker_port,
    )
    with ThreadingHTTPServer(('127.0.0.1', args.port), handler) as server:
        print(f'ChessEver preview at http://localhost:{args.port}', flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == '__main__':
    main()
