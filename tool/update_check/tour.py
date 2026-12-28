"""Opens the main views of the trial build and keeps pictures. Mac: opens a game file and shows whether the engine calculates."""
import os, pathlib, subprocess, sys, time
if sys.platform == 'darwin':
    new, out = os.path.abspath(sys.argv[1]), pathlib.Path(sys.argv[2]); out.mkdir(exist_ok=True)
    def sh(*a): return subprocess.run(a, capture_output=True, text=True).stdout.strip()
    app = '/Applications/Chessever.app'; sh('hdiutil', 'attach', '-nobrowse', '-readonly', '-mountpoint', '/tmp/tour', new); sh('ditto', '/tmp/tour/Chessever.app', app); sh('hdiutil', 'detach', '/tmp/tour', '-force')
    print('version', sh('defaults', 'read', app + '/Contents/Info', 'CFBundleShortVersionString'), flush=True)
    game = '/tmp/test-game.pgn'; pathlib.Path(game).write_text('[Event "Engine check"]\n[White "One"]\n[Black "Two"]\n[Result "*"]\n\n1. e4 c5 2. Nf3 a6 3. g3 d6 4. Bg2 e5 *\n')
    sh('open', '-a', app); time.sleep(15); sh('screencapture', '-x', str(out / '1-home.png')); sh('open', '-a', app, game); most = 0.0
    for i in range(12):
        time.sleep(4); rows = [r for r in sh('ps', '-axo', 'pid,time,%cpu,command').splitlines() if 'engine/stockfish' in r]; print(i, rows, flush=True)
        for r in rows: m, sec = r.split()[1].split(':')[-2:]; most = max(most, int(m) * 60 + float(sec))
        if i in (2, 6, 11): sh('screencapture', '-x', str(out / f'game-{i}.png'))
    print('PASS' if most > 1 else 'FAIL', 'engine calculated for', most, 'seconds of processor time', flush=True); sys.exit(0 if most > 1 else 1)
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
