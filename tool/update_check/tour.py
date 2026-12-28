"""Opens the main views of the trial build and keeps pictures. Mac: opens a game file and shows whether the engine calculates."""
import os, pathlib, subprocess, sys, time
if sys.platform == 'darwin':
    import Quartz as Q
    out = pathlib.Path(sys.argv[2]); out.mkdir(exist_ok=True)
    def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
    def shot(n): sh('screencapture', '-x', str(out / f'{n}.png'))
    def engine():
        t = 0.0
        for r in sh('ps', '-axo', 'pid,time,command').splitlines():
            if 'engine/stockfish' in r: m, s = r.split()[1].split(':')[-2:]; t += int(m) * 60 + float(s)
        return t
    def click(x, y):
        for t in (Q.kCGEventMouseMoved, Q.kCGEventLeftMouseDown, Q.kCGEventLeftMouseUp): Q.CGEventPost(Q.kCGHIDEventTap, Q.CGEventCreateMouseEvent(None, t, (x, y), Q.kCGMouseButtonLeft)); time.sleep(.15)
    def window():
        for w in Q.CGWindowListCopyWindowInfo(Q.kCGWindowListOptionOnScreenOnly, 0):
            b = w['kCGWindowBounds']
            if w['kCGWindowOwnerName'].lower() == 'chessever' and b['Width'] > 600: return b
    game = '/Users/runner/test-game.pgn'; pathlib.Path(game).write_text('[Event "Engine check"]\n[White "One"]\n[Black "Two"]\n[Result "*"]\n\n1. e4 c5 2. Nf3 a6 3. g3 d6 4. Bg2 e5 *\n')
    app = '/Applications/Chessever.app'; good = {}
    for name, dmg in (('old', sys.argv[3]), ('new', sys.argv[1])):
        sh('pkill', '-f', 'Chessever.app'); time.sleep(3); sh('rm', '-rf', app)
        sh('hdiutil', 'attach', '-nobrowse', '-readonly', '-mountpoint', '/tmp/tour', os.path.abspath(dmg)); sh('ditto', '/tmp/tour/Chessever.app', app); sh('hdiutil', 'detach', '/tmp/tour', '-force')
        sh('open', '-a', app); time.sleep(16); w = window(); print(name, sh('defaults', 'read', app + '/Contents/Info', 'CFBundleShortVersionString'), dict(w or {}), 'engine', engine(), flush=True); shot(name + '-1-home')
        if w: click(w['X'] + w['Width'] * .62, w['Y'] + w['Height'] * .85)
        time.sleep(12); e1 = engine(); shot(name + '-2-board'); time.sleep(6); e2 = engine(); print(name, 'board clicked, engine', e1, e2, flush=True)
        r = subprocess.run(['open', '-a', app, game], capture_output=True, text=True); time.sleep(10); print(name, 'game file', r.returncode, r.stderr.strip()[:200], 'engine', engine(), flush=True); shot(name + '-3-file'); good[name] = max(e2, engine())
    print('seconds of engine time', good, flush=True); sys.exit(0 if good['new'] > 3 else 1)
import ctypes
from PIL import ImageGrab
new, out = os.path.abspath(sys.argv[1]), pathlib.Path(sys.argv[2]); out.mkdir(exist_ok=True)
ctypes.windll.shcore.SetProcessDpiAwareness(2); u = ctypes.windll.user32
app = r'C:\tour'
subprocess.run([new, '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CHESSEVER_RELAUNCH=0', '/DIR=' + app])
p = subprocess.Popen([app + r'\Chessever.exe'], cwd=app, stdout=open(out / 'tour.log', 'wb'), stderr=subprocess.STDOUT)
def click(x, y, wait=4):
    u.SetCursorPos(x, y); time.sleep(.3); u.mouse_event(2, 0, 0, 0, 0); time.sleep(.1); u.mouse_event(4, 0, 0, 0, 0); time.sleep(wait)
def key(*ks, wait=2):
    for k in ks: u.keybd_event(k, 0, 0, 0)
    for k in reversed(ks): u.keybd_event(k, 0, 2, 0)
    time.sleep(wait)
n = 0
def shot(name):
    global n; n += 1; ImageGrab.grab().save(out / f'{n:02}-{name}.png'); print(name, 'running' if p.poll() is None else f'STOPPED {p.poll()}', flush=True)
time.sleep(14); shot('home')
click(270, 455, 7); shot('event')
click(68, 194); click(205, 333, 5); shot('past-events')
click(548, 500, 8); shot('game')
click(68, 465, 5); shot('board')
click(480, 560, 1); click(480, 430, 3); shot('board-after-clicks')
click(68, 570, 6); shot('premium')
key(0x1B); click(68, 98, 4); shot('account')
key(0x1B); click(68, 620, 4); shot('settings')
sys.exit(0 if p.poll() is None else 1)
