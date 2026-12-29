"""linux_tour.py <package.deb> <out>: the real app on a clean Linux machine: engine on a board, Escape while dragging a card. Runs only on a throwaway GitHub machine."""
import os, pathlib, re, shutil, subprocess, sys, time
from PIL import Image
deb, out = os.path.abspath(sys.argv[1]), pathlib.Path(sys.argv[2]); out.mkdir(parents=True, exist_ok=True); n = [0]; good = {}
def sh(*a): r = subprocess.run(a, capture_output=True, text=True, errors='replace'); return (r.stdout + r.stderr).strip()
def say(name, ok, detail=''): good[name] = bool(ok); print('PASS' if ok else 'LOOK', '[linux]', name, detail, flush=True)
def grab(path): sh('import', '-window', 'root', str(path)); return Image.open(path).convert('RGB')
def shot(name): n[0] += 1; grab(out / f'linux-{n[0]:02}-{name}.png')
def window():
    """The largest window of the app: x, y, width, height."""
    best = None
    for i in sh('xdotool', 'search', '--onlyvisible', '--name', '.').split():
        if not i.isdigit(): continue
        g = dict(re.findall(r'^(X|Y|WIDTH|HEIGHT)=(-?\d+)$', sh('xdotool', 'getwindowgeometry', '--shell', i), re.M))
        if len(g) == 4 and int(g['WIDTH']) > 600 and (not best or int(g['WIDTH']) * int(g['HEIGHT']) > best[2] * best[3]) and 'hessever' in sh('xdotool', 'getwindowclassname', i).lower() + sh('xdotool', 'getwindowname', i).lower():
            best = (int(g['X']), int(g['Y']), int(g['WIDTH']), int(g['HEIGHT']))
    return best
def spot(fx, fy): x, y, w, h = window(); return int(x + w * fx), int(y + h * fy)
def move(fx, fy): sh('xdotool', 'mousemove', *map(str, spot(fx, fy)))
def at(fx, fy, wait=4): move(fx, fy); time.sleep(.2); sh('xdotool', 'click', '1'); time.sleep(wait)
def on_home():
    """Home is marked in the side bar as long as no tab stands in front."""
    im = grab('/tmp/look.png'); x, y, _, _ = window(); home, empty = im.getpixel((x + 22, y + 182)), im.getpixel((x + 22, y + 600)); return sum(abs(a - b) for a, b in zip(home, empty)) > 25
def engine():
    """CPU seconds of all Stockfish processes, and how many there are."""
    total, count = 0, 0
    for p in pathlib.Path('/proc').glob('[0-9]*'):
        try:
            if 'stockfish' not in os.path.basename(os.readlink(p / 'exe')).lower(): continue
            f = (p / 'stat').read_text().rsplit(')', 1)[1].split(); total += (int(f[11]) + int(f[12])) / os.sysconf('SC_CLK_TCK'); count += 1
        except OSError: pass
    return round(total, 1), count
def start(name, wait):
    p = subprocess.Popen(['/usr/bin/chessever'], stdout=open(out / f'{name}.log', 'wb'), stderr=subprocess.STDOUT); time.sleep(wait); return p
def stop(): sh('pkill', '-x', 'Chessever'); time.sleep(3)
r = subprocess.run(['sudo', 'apt-get', 'install', '-y', '--no-install-recommends', deb], capture_output=True, text=True); say('installs', r.returncode == 0, r.stderr[-200:])
print(sh('dpkg-query', '-W', 'chessever'), flush=True); wm = subprocess.Popen(['openbox'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); time.sleep(2)
start('tour-1', 25); print('window', window(), flush=True); shot('home'); e0 = engine(); tries = 0
for tries in range(5):
    at(.52, .80, 7)
    if not on_home(): break
say('a board is open', not on_home(), f'after {tries + 1} clicks'); time.sleep(8); shot('board')
time.sleep(6); e1 = engine(); shot('board-later'); say('board engine calculates', e1[0] - e0[0] > 1, f'{e0} -> {e1}'); stop()
start('tour-2', 20); at(.22, .85, 12); shot('event'); say('the event is open', not on_home())
move(.25, .80); time.sleep(.2); sh('xdotool', 'mousedown', '1'); time.sleep(.5)
for i in range(1, 16): move(.25 + .35 * i / 20, .80 - .25 * i / 20); time.sleep(.04)
time.sleep(.6); shot('dragging'); sh('xdotool', 'key', 'Escape'); time.sleep(1); shot('escape-while-dragging'); say('Escape while dragging leaves the tab open', not on_home())
sh('xdotool', 'mouseup', '1'); time.sleep(2); shot('let-go'); say('nothing opened or closed after letting go', not on_home())
sh('xdotool', 'key', 'Escape'); time.sleep(2); shot('next-escape'); say('the next Escape closes the tab', on_home()); stop(); wm.terminate()
print('results', good, flush=True)
