"""Opens the main views of the trial build on Windows and keeps pictures."""
import ctypes, os, pathlib, subprocess, sys, time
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
