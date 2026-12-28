"""mac_tour.py <dmg> <out> [x86_64]: opens game files in every state of the app and lets both engines move. Runs only on a throwaway GitHub Mac."""
import os, pathlib, subprocess, sys, time
import Quartz as Q
dmg, out, arch = os.path.abspath(sys.argv[1]), pathlib.Path(sys.argv[2]), (sys.argv[3] if len(sys.argv) > 3 else 'arm64'); out.mkdir(exist_ok=True)
app, exe, n, good = '/Applications/Chessever.app', '/Applications/Chessever.app/Contents/MacOS/chessever', [0], {}
def sh(*a, t=60):
    r = subprocess.run(a, capture_output=True, text=True, timeout=t); return (r.stdout + r.stderr).strip()
def shot(name): n[0] += 1; sh('screencapture', '-x', str(out / f'{arch}-{n[0]:02}-{name}.png'))
def say(name, ok, detail=''): good[name] = ok; print('PASS' if ok else 'LOOK', f'[{arch}]', name, detail, flush=True)
def engine():
    t, rows = 0.0, [r for r in sh('ps', '-axo', 'pid,time,command').splitlines() if 'stockfish' in r and 'ps -axo' not in r]
    for r in rows: m, s = r.split()[1].split(':')[-2:]; t += int(m) * 60 + float(s)
    return round(t, 1), len(rows)
def window():
    for w in Q.CGWindowListCopyWindowInfo(Q.kCGWindowListOptionOnScreenOnly, 0):
        b = w['kCGWindowBounds']
        if w['kCGWindowOwnerName'].lower() == 'chessever' and b['Width'] > 600: return b
def click(fx, fy, wait=4):
    b = window()
    if not b: return print('no window to click', flush=True)
    for t in (Q.kCGEventMouseMoved, Q.kCGEventLeftMouseDown, Q.kCGEventLeftMouseUp): Q.CGEventPost(Q.kCGHIDEventTap, Q.CGEventCreateMouseEvent(None, t, (b['X'] + fx, b['Y'] + fy), Q.kCGMouseButtonLeft)); time.sleep(.15)
    time.sleep(wait)
def drag_and_escape(fx, fy, tx, ty):
    """Picks a card up, presses Escape on the way and lets go."""
    b = window()
    if not b: return print('no window to drag in', flush=True)
    p = lambda k: (b['X'] + b['Width'] * (fx + (tx - fx) * k), b['Y'] + b['Height'] * (fy + (ty - fy) * k)); post = lambda t, k: (Q.CGEventPost(Q.kCGHIDEventTap, Q.CGEventCreateMouseEvent(None, t, p(k), Q.kCGMouseButtonLeft)), time.sleep(.04))
    post(Q.kCGEventMouseMoved, 0); post(Q.kCGEventLeftMouseDown, 0); time.sleep(.3)
    for i in range(1, 16): post(Q.kCGEventLeftMouseDragged, i / 20)
    time.sleep(.6); shot('dragging')
    for down in (True, False): Q.CGEventPost(Q.kCGHIDEventTap, Q.CGEventCreateKeyboardEvent(None, 53, down)); time.sleep(.05)
    time.sleep(1); shot('escape-while-dragging'); say('Escape while dragging leaves the tab open', not on_home()); post(Q.kCGEventLeftMouseUp, .75); time.sleep(2); shot('let-go'); say('nothing opened or closed after letting go', not on_home())
    for down in (True, False): Q.CGEventPost(Q.kCGHIDEventTap, Q.CGEventCreateKeyboardEvent(None, 53, down)); time.sleep(.05)
    time.sleep(2); shot('next-escape'); say('the next Escape closes the tab', on_home())
def opened(name):
    """The app remembers each opened file in its own database."""
    d = pathlib.Path.home() / 'Library/Application Support/com.chessever.desktop'
    return any(name.encode() in p.read_bytes() for p in d.rglob('chessever_app.db*'))
def pgn(name, white):
    p = pathlib.Path.home() / 'Games' / name; p.parent.mkdir(exist_ok=True)
    p.write_text(f'[Event "Tour"]\n[White "{white}"]\n[Black "Other"]\n[Result "1-0"]\n\n1. e4 c5 2. Nf3 a6 3. g3 d6 4. Bg2 e5 1-0\n'); return str(p)
def start(*files): sh('open', '--arch', arch, '-a', app, *files)
def at(fx, fy, wait=4):
    b = window()
    if b: click(b['Width'] * fx, b['Height'] * fy, wait)
    else: print('no window to click', flush=True)
def until(done, longest):
    """The very first start prepares a database; on an Intel Mac that takes longer."""
    t = time.time()
    while not done() and time.time() - t < longest: time.sleep(2)
    print('waited', round(time.time() - t), 's more', flush=True)
def on_home():
    """Home is marked in the side bar as long as no board stands in front."""
    from PIL import Image
    b = window(); p = '/tmp/look.png'; sh('screencapture', '-x', p); im = Image.open(p).convert('RGB'); k = im.width / Q.CGDisplayBounds(Q.CGMainDisplayID()).size.width
    dot = lambda fx, fy: im.getpixel((int((b['X'] + b['Width'] * fx) * k), int((b['Y'] + b['Height'] * fy) * k)))
    return sum(abs(x - y) for x, y in zip(dot(.017, .256), dot(.017, .45))) > 25
def dismiss(): at(.5, .02, 2)  # beside the note that this package is for another kind of Mac
def forget():
    """A Mac that never had ChessEver."""
    d = pathlib.Path.home() / 'Library'; sh('rm', '-rf', str(d / 'Application Support/com.chessever.desktop')); sh('defaults', 'delete', 'com.chessever.desktop')
def server(blocked):
    """Without the account server no guest account can be made, and the welcome screen comes first."""
    line = '127.0.0.1 oelbsuggrzyqwzmvidju.supabase.co'
    sh('sudo', 'sh', '-c', f"echo '{line}' >> /etc/hosts" if blocked else "sed -i '' '/supabase.co/d' /etc/hosts"); sh('sudo', 'dscacheutil', '-flushcache'); sh('sudo', 'killall', '-HUP', 'mDNSResponder')
def crashes():
    d = pathlib.Path.home() / 'Library/Logs/DiagnosticReports'; return {p for p in d.rglob('*') if p.suffix in ('.ips', '.crash') and 'chessever' in p.name.lower()}
def quit_app():
    before = crashes(); t = time.time(); print('quit asked:', sh('osascript', '-e', 'tell application "ChessEver" to quit')[:120], flush=True)
    while time.time() - t < 12 and sh('pgrep', '-f', exe): time.sleep(.5)
    gone = not sh('pgrep', '-f', exe); took = round(time.time() - t, 1); sh('pkill', '-f', exe); time.sleep(4); new = crashes() - before
    for p in new: (out / f'{arch}-{n[0]:02}-{p.name}.txt').write_bytes(p.read_bytes())
    say('app quits cleanly', gone and not new, f'after {took} s, {len(new)} crash reports')
sh('defaults', 'write', 'com.apple.CrashReporter', 'DialogType', 'none')
sh('rm', '-rf', app); sh('hdiutil', 'attach', '-nobrowse', '-readonly', '-mountpoint', '/tmp/tour', dmg, t=200); sh('ditto', '/tmp/tour/Chessever.app', app, t=200); sh('hdiutil', 'detach', '/tmp/tour', '-force')
print('version', sh('defaults', 'read', app + '/Contents/Info', 'CFBundleShortVersionString'), 'on', sh('uname', '-m'), 'as', arch, flush=True)
forget(); a = pgn('closed app.pgn', 'Closed'); start(a); time.sleep(24); dismiss(); until(lambda: opened('closed app.pgn'), 60); shot('file-first-start'); say('file starts the app for the first time', opened('closed app.pgn')); pid = sh('pgrep', '-f', exe).split()[:1]; print('code type', [l for l in sh('vmmap', '-summary', pid[0]).splitlines() if 'Code Type' in l] if pid else 'NOT RUNNING', flush=True)
b = pgn('Größe ünd  spaces é.pgn', 'Accents'); start(b); time.sleep(9); shot('file-app-open'); say('file with accents and spaces, app open', opened('spaces'))
print(sh('osascript', '-e', 'tell application "System Events" to set value of attribute "AXMinimized" of window 1 of process "ChessEver" to true')[:160], flush=True); time.sleep(3); shot('minimised'); away = window() is None
c = pgn('minimised.pgn', 'Minimised'); start(c); time.sleep(9); shot('file-app-minimised'); say('window comes back from the Dock', away and window() is not None, f'was away {away}'); say('file opened while minimised', opened('minimised.pgn'))
if window() is None: sh('osascript', '-e', 'tell application "System Events" to set value of attribute "AXMinimized" of window 1 of process "ChessEver" to false'); time.sleep(3)
two = [pgn('first of two.pgn', 'First'), pgn('second of two.pgn', 'Second')]; start(*two); time.sleep(11); shot('two-files'); say('two files at once', opened('first of two.pgn') and opened('second of two.pgn'))
quit_app(); start(); time.sleep(20); dismiss(); e0 = engine()
for tries in range(5):
    at(.52, .80, 7)
    if not on_home(): break
say('a board is open', not on_home(), f'after {tries + 1} clicks'); time.sleep(8); shot('board')
time.sleep(6); e1 = engine(); shot('board-later'); say('board engine calculates', e1[0] - e0[0] > 1, f'{e0} -> {e1}')
quit_app(); start(); time.sleep(18); dismiss(); at(.22, .87, 11); shot('event'); drag_and_escape(.25, .82, .60, .55)
quit_app(); forget(); server(blocked=True); w1 = pgn('welcome.pgn', 'Welcome'); start(w1); time.sleep(45); dismiss(); shot('welcome-with-file'); say('file waits behind the welcome screen', not opened('welcome.pgn'))
server(blocked=False); time.sleep(2)
at(.5, .70, 10); shot('continued-as-guest')
time.sleep(6); shot('after-welcome'); say('file opens after the welcome screen', opened('welcome.pgn'))
quit_app(); print('results', arch, good, flush=True)
