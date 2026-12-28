"""Updates a real installed ChessEver to a trial build with its own updater.

Runs on a throwaway GitHub machine. The old app is unchanged except for the
address of its update feed, which points at this machine.
"""
import base64, glob, hashlib, http.server, json, os, pathlib, plistlib, re, shutil, sqlite3
import subprocess, sys, threading, time

OLD, NEW, VERSION, FEED, OUT = (os.path.abspath(a) if i != 2 else a for i, a in enumerate(sys.argv[1:6]))
MAC, WIN = sys.platform == 'darwin', sys.platform == 'win32'
KEY = os.environ.get('UPDATE_KEY') or ('windows' if WIN else 'macos')
LIVE = os.environ.get('LIVE_FEED') == '1'
PORT = 8123
HOME = pathlib.Path.home()
results, os_out = {}, pathlib.Path(OUT)
os_out.mkdir(parents=True, exist_ok=True)
t0 = time.time()


def log(*a):
    print(f'[{time.time()-t0:6.1f}s]', *a, flush=True)


def check(name, ok, detail=''):
    results[name] = bool(ok)
    log('PASS' if ok else 'FAIL', name, detail)


def run(*a, **k):
    return subprocess.run(a, capture_output=True, text=True, errors='replace', **k)


def shot(name):
    p = str(os_out / f'{name}.png')
    if MAC:
        r = run('screencapture', '-x', p)
        if not os.path.exists(p):
            log('no picture on this machine:', r.stderr.strip()[:120])
    else:
        from PIL import ImageGrab
        ImageGrab.grab().save(p)
    return p


def digest(p):
    return base64.b64encode(hashlib.blake2b(pathlib.Path(p).read_bytes()).digest()).decode()


def files(root):
    out = {}
    for d, _, fs in os.walk(root):
        for f in fs:
            p = os.path.join(d, f)
            r = os.path.relpath(p, root).replace(os.sep, '/')
            # The crash reporter's working folder, made by the running app.
            if not os.path.islink(p) and not re.match(r'^unins\d{3}\.', r) and r != '.DS_Store' and not r.startswith('.sentry-native/'):
                out[r] = p
    return out


def install(src, dest):
    """Returns the folder the updater treats as the app."""
    if MAC:
        m = f'/tmp/mnt{len(results)}{int(time.time())}'
        run('hdiutil', 'attach', '-nobrowse', '-readonly', '-mountpoint', m, src)
        run('ditto', m + '/Chessever.app', dest)
        run('hdiutil', 'detach', m, '-force')
        return dest + '/Contents'
    r = run(src, '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CHESSEVER_RELAUNCH=0', '/DIR=' + dest)
    log('installer exit', r.returncode)
    return dest


def exe(app):
    return app + '/MacOS/chessever' if MAC else os.path.join(app, 'Chessever.exe')


def pids(app):
    if MAC:
        return [int(x) for x in run('pgrep', '-i', '-f', exe(app)).stdout.split()]
    o = run('powershell', '-NoProfile', '-Command', 'Get-Process Chessever -ErrorAction SilentlyContinue | % Id').stdout
    return [int(x) for x in o.split()]


def quit_app(app):
    if MAC:
        run('pkill', '-i', '-f', exe(app))
    else:
        run('taskkill', '/IM', 'Chessever.exe', '/F')
    for _ in range(20):
        if not pids(app):
            return
        time.sleep(0.5)


def start(app, name):
    return subprocess.Popen([exe(app)], cwd=os.path.dirname(exe(app)), stdout=open(os_out / f'{name}.log', 'wb'), stderr=subprocess.STDOUT)


def support():
    if MAC:
        return HOME / 'Library/Application Support/com.chessever.desktop'
    hits = glob.glob(str(pathlib.Path(os.environ['APPDATA']) / 'ChessEver' / '*'))
    return pathlib.Path(hits[0]) if hits else pathlib.Path(os.environ['APPDATA']) / 'ChessEver'


def prefs():
    if MAC:
        o = subprocess.run(['defaults', 'export', 'com.chessever.desktop', '-'], capture_output=True).stdout
        return plistlib.loads(o) if o else {}
    p = support() / 'shared_preferences.json'
    return json.loads(p.read_text('utf-8')) if p.exists() else {}


def account():
    """The signed-in account's id, shortened. Never prints a token."""
    for k, v in prefs().items():
        if 'auth-token' in k and isinstance(v, str):
            m = re.search(r'"user":\{"id":"([0-9a-f-]{36})"', v.replace(' ', ''))
            if m:
                return hashlib.sha256(m.group(1).encode()).hexdigest()[:12]
    return None


def theme():
    return next((v for k, v in prefs().items() if k.endswith('appearance.mode.v1')), None)


def looks_dark(name):
    """None when this machine takes no pictures."""
    p = os_out / f'{name}.png'
    if not p.exists():
        return None
    from PIL import Image
    im = Image.open(p).convert('L')
    w, h = im.size
    x = sorted(im.crop((w // 4, h // 3, w * 3 // 4, h * 3 // 5)).resize((60, 40)).getdata())
    log(name, 'middle brightness', x[len(x) // 2])
    return x[len(x) // 2] < 90


def databases():
    return [p for p in support().rglob('*.db') if p.name == 'chessever_app.db'] + \
        [p for p in (HOME / 'Documents').rglob('chessever_app.db')]


def wait(what, fn, limit):
    end = time.time() + limit
    while time.time() < end:
        v = fn()
        if v:
            return v
        time.sleep(1)
    log('gave up waiting for', what)


def click_at(x, y):
    import Quartz as Q
    for t in (Q.kCGEventMouseMoved, Q.kCGEventLeftMouseDown, Q.kCGEventLeftMouseUp):
        Q.CGEventPost(Q.kCGHIDEventTap, Q.CGEventCreateMouseEvent(None, t, (x, y), Q.kCGMouseButtonLeft))
        time.sleep(0.15)


def click_by_window():
    """Without a picture: the window is centred on, the button is in its card."""
    import Quartz as Q
    for w in Q.CGWindowListCopyWindowInfo(Q.kCGWindowListOptionOnScreenOnly, 0):
        b = w['kCGWindowBounds']
        if w['kCGWindowOwnerName'].lower() == 'chessever' and b['Width'] > 600:
            log('window', dict(b))
            for dy in (97, 85, 109, 73, 121):
                click_at(b['X'] + b['Width'] / 2 + 134, b['Y'] + b['Height'] / 2 + dy)
                time.sleep(0.7)
            return True


def window_box(app):
    """left, top, right of the app's main window, in click coordinates."""
    if MAC:
        import Quartz as Q
        for w in Q.CGWindowListCopyWindowInfo(Q.kCGWindowListOptionOnScreenOnly, 0):
            b = w['kCGWindowBounds']
            if w['kCGWindowOwnerName'].lower() == 'chessever' and b['Width'] > 600:
                return b['X'], b['Y'], b['X'] + b['Width']
        return None
    import ctypes
    from ctypes import wintypes as W
    u, mine, found = ctypes.windll.user32, set(pids(app)), []

    @ctypes.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)
    def each(h, _):
        p, r, o = W.DWORD(), W.RECT(), W.POINT(0, 0)
        u.GetWindowThreadProcessId(W.HWND(h), ctypes.byref(p))
        u.GetClientRect(W.HWND(h), ctypes.byref(r))
        u.ClientToScreen(W.HWND(h), ctypes.byref(o))
        if p.value in mine and u.IsWindowVisible(W.HWND(h)) and r.right > 600:
            found.append((o.x, o.y, o.x + r.right))
        return True
    u.EnumWindows(each, 0)
    return found[0] if found else None


def click_update_chip(app, old_pids):
    """24.x to 24.x: the small Update button at the end of the tab strip."""
    box = window_box(app)
    log('window', box)
    if not box:
        return False
    right = box[2] - 8 - (0 if MAC else 138)
    for dx in (38, 26, 54, 68):
        x, y = int(right - dx), int(box[1] + 23)
        log('click', x, y)
        if MAC:
            click_at(x, y)
        else:
            import ctypes
            u = ctypes.windll.user32
            u.SetCursorPos(x, y)
            time.sleep(0.4)
            u.mouse_event(2, 0, 0, 0, 0)
            time.sleep(0.12)
            u.mouse_event(4, 0, 0, 0, 0)
        for _ in range(12):
            if not (old_pids & set(pids(app))):
                return True
            time.sleep(1)
        shot(f'1c-after-click-{dx}')
    return False


def click_white_button(png):
    """The update window's button is the one large near-white block."""
    if not os.path.exists(png):
        return click_by_window()
    from PIL import Image
    im = Image.open(png).convert('L')
    w, h = im.size
    px = im.load()
    step, best = 2, None
    seen = set()
    for y in range(h // 5, h * 9 // 10, step):
        for x in range(w // 5, w * 9 // 10, step):
            if (x, y) in seen or px[x, y] < 235:
                continue
            stack, pts = [(x, y)], []
            seen.add((x, y))
            while stack:
                a, b = stack.pop()
                pts.append((a, b))
                for c in ((a + step, b), (a - step, b), (a, b + step), (a, b - step)):
                    if c not in seen and 0 <= c[0] < w and 0 <= c[1] < h and px[c] >= 235:
                        seen.add(c)
                        stack.append(c)
            xs, ys = [p[0] for p in pts], [p[1] for p in pts]
            bw, bh = max(xs) - min(xs), max(ys) - min(ys)
            if bw > 80 and 20 < bh < 110 and (best is None or len(pts) > best[0]):
                best = (len(pts), (min(xs) + max(xs)) // 2, (min(ys) + max(ys)) // 2, bw, bh)
    log('button', best, 'screen', (w, h))
    if not best:
        return False
    _, x, y, _, _ = best
    if MAC:
        import Quartz as Q
        b = Q.CGDisplayBounds(Q.CGMainDisplayID())
        x, y = x * b.size.width / w, y * b.size.height / h
        click_at(x, y)
    else:
        import ctypes
        u = ctypes.windll.user32
        u.SetCursorPos(x, y)
        time.sleep(0.3)
        u.mouse_event(2, 0, 0, 0, 0)
        time.sleep(0.12)
        u.mouse_event(4, 0, 0, 0, 0)
    return True


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a):
        pass


def main():
    if WIN:
        import ctypes
        ctypes.windll.shcore.SetProcessDpiAwareness(2)
    base = '/Applications/Chessever.app' if MAC else os.path.join(os.environ['LOCALAPPDATA'], 'Programs', 'ChessEver')
    fresh = install(NEW, '/tmp/new/Chessever.app' if MAC else r'C:\chessever-new')
    want = {r: digest(p) for r, p in files(fresh).items()}
    log('trial build files', len(want))
    check('trial build has files', len(want) > 1000)

    app = install(OLD, base)
    if not LIVE:
        web = pathlib.Path('/tmp/web' if MAC else r'C:\web')
        arch = web / 'archive' / f'{VERSION}-{KEY}'
        for r, p in files(fresh).items():
            (arch / r).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(p, arch / r)
        (arch / 'hashes.json').write_text(json.dumps([{'path': r, 'calculatedHash': h, 'length': os.path.getsize(arch / r)} for r, h in sorted(want.items())]))
        feed = json.loads(pathlib.Path(FEED).read_text())
        for i in feed['items']:
            i['version'], i['shortVersion'] = VERSION.split('+')[0], int(VERSION.split('+')[1])
            i['url'] = f'http://127.0.0.1:{PORT}/archive/{VERSION.replace("+", "%2B")}-{i["platform"]}'
        real = b'https://chessever.com/updates/desktop/app-archive.json'
        mine = f'http://127.0.0.1:{PORT}/'.encode()
        name = b'a' * (len(real) - len(mine) - 5) + b'.json'
        (web / name.decode()).write_text(json.dumps(feed))
        snapshot = app + '/Frameworks/App.framework/Versions/A/App' if MAC else os.path.join(app, 'data', 'app.so')
        b = pathlib.Path(snapshot).read_bytes()
        log('feed address found', b.count(real), 'times')
        pathlib.Path(snapshot).write_bytes(b.replace(real, mine + name))
        if MAC:
            log('re-sign', run('codesign', '--force', '--deep', '-s', '-', base).stderr.strip()[-200:])
        srv = http.server.ThreadingHTTPServer(('127.0.0.1', PORT), lambda *a: Quiet(*a, directory=str(web)))
        threading.Thread(target=srv.serve_forever, daemon=True).start()

    before_files = files(app)
    gone = sorted(set(before_files) - set(want))
    log('the update must delete', len(gone), gone[:6])

    start(app, 'old-app')
    staged = wait('the update to be downloaded', lambda: (support() / 'desktop_update_staged_download.json').exists(), 240)
    time.sleep(4)
    if KEY == 'macos-x64':
        # On an Apple Silicon machine the Intel package first shows its
        # "Wrong Mac package" notice; this is its Dismiss button.
        shot('0-chip-notice')
        click_at(643, 424)
        time.sleep(2)
    pic = shot('1-update-window')
    check('old app downloaded the update by itself', staged)
    who = account()
    check('old app has an account', who)
    dbs = databases()
    log('databases', [str(d) for d in dbs])
    old_pids = set(pids(app))
    look = theme()
    log("look before the update", look)
    click_update_chip(app, old_pids)
    gone_ok = wait('the old app to quit', lambda: not (old_pids & set(pids(app))), 40)
    if not gone_ok:
        shot('1b-after-click')
    check('Restart & Update closes the old app', gone_ok)
    back = wait('the app to come back', lambda: set(pids(app)) - old_pids, 90)
    check('the app restarts by itself', back)
    time.sleep(8)
    shot('2-after-update')
    time.sleep(14)
    shot('3-after-update-later')
    check('light or dark choice is unchanged', look and theme() == look, (look, theme()))
    check('the new app is still running after 20 s', set(pids(app)) - old_pids)
    check('it knows it is the new version', not (support() / 'desktop_update_install_marker.json').exists())
    if MAC:
        r = run('codesign', '--verify', '--deep', '--strict', '--verbose=1', base)
        check('signature is intact', r.returncode == 0, r.stderr.strip()[-300:])
        r = run('spctl', '-a', '-vv', base)
        check('Apple notarisation accepted', r.returncode == 0, r.stderr.strip()[-200:])
        log('version', run('defaults', 'read', app + '/Info', 'CFBundleShortVersionString').stdout.strip())
    quit_app(app)
    time.sleep(3)
    now = {r: digest(p) for r, p in files(app).items()}
    diff = [r for r in set(now) | set(want) if now.get(r) != want.get(r)]
    check('installed files equal the trial build', not diff, diff[:8])
    check('same account after the update', who and account() == who)

    # User data: rows written before must still be there when 24.x opens them.
    for d in dbs:
        c = sqlite3.connect(d)
        c.execute("INSERT OR REPLACE INTO key_value_store VALUES('update-check','kept','string')")
        c.commit()
        tables = sorted(r[0] for r in c.execute("SELECT name FROM sqlite_master WHERE type='table'"))
        log(d.name, tables, 'settings rows', c.execute('SELECT count(*) FROM key_value_store').fetchone())
        c.close()
    p = start(app, 'new-app-cold')
    time.sleep(15)
    shot('4-cold-start')
    check('cold start of the new app', p.poll() is None, p.poll())
    text = (os_out / 'new-app-cold.log').read_text('utf-8', 'replace')
    check('first frame drawn', 'first frame' in text)
    if WIN:
        first = pids(app)
        run('powershell', '-NoProfile', '-Command', "Start-Process 'chessever://billing/cancel'")
        time.sleep(10)
        shot('5-payment-link-open')
        check('payment link reuses the open app', pids(app) == first, (first, pids(app)))
    log('start log:\n' + '\n'.join(l[:200] for l in text.splitlines()[:70]))
    quit_app(app)
    if WIN:
        run('powershell', '-NoProfile', '-Command', "Start-Process 'chessever://billing/cancel'")
        time.sleep(15)
        shot('6-payment-link-closed')
        check('payment link opens one app when closed', len(pids(app)) == 1, pids(app))
        quit_app(app)
    for d in dbs:
        c = sqlite3.connect(d)
        check('saved settings row survived', c.execute("SELECT value FROM key_value_store WHERE key='update-check'").fetchone() == ('kept',))
        check('database is healthy', c.execute('PRAGMA integrity_check').fetchone() == ('ok',))
        c.close()
    check('same account after another start', who and account() == who)
    # A new install: no settings, no data, and nothing left running.
    check('nothing is running before the new install', not pids(app))
    shutil.rmtree(support(), ignore_errors=True)
    if MAC:
        run('defaults', 'delete', 'com.chessever.desktop')
        time.sleep(2)
    start(app, 'new-install')
    time.sleep(12)
    shot('7-new-install')
    log('computer is dark:', run('defaults', 'read', '-g', 'AppleInterfaceStyle').stdout.strip() == 'Dark' if MAC else 'no, light')
    check('a new install follows the computer', theme() == 'system' and looks_dark('7-new-install') is not True, theme())
    quit_app(app)


try:
    main()
except Exception as e:  # keep the pictures and the summary
    import traceback
    traceback.print_exc()
    results['script finished'] = False
    try:
        shot('error')
    except Exception:
        pass
(os_out / 'result.json').write_text(json.dumps(results, indent=1))
print('\n'.join(f'{"PASS" if v else "FAIL"}  {k}' for k, v in results.items()))
sys.exit(0 if results and all(results.values()) else 1)
