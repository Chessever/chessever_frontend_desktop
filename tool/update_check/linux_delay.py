"""linux_delay.py <package.deb> <out> <round id> <HH:MM:SS UTC>: are the cards of the installed app on time?
Takes pictures of the World Blitz page while round_log.dart notes every 2 seconds what the database said. Compared afterwards. Runs only on a throwaway GitHub machine."""
import datetime, os, pathlib, re, subprocess, sys, time
deb, out, rnd, at = os.path.abspath(sys.argv[1]), pathlib.Path(sys.argv[2]).resolve(), sys.argv[3], sys.argv[4]; out.mkdir(parents=True, exist_ok=True)
here = pathlib.Path(__file__).resolve().parent
def sh(*a): r = subprocess.run(a, capture_output=True, text=True, errors='replace'); return (r.stdout + r.stderr).strip()
def shot(name):
    t = time.time(); sh('import', '-window', 'root', str(out / f'{name}-{t:.1f}.png')); print(name, f'{t:.1f}', time.strftime('%H:%M:%S', time.gmtime(t)), flush=True)
def window():
    best = None
    for i in sh('xdotool', 'search', '--onlyvisible', '--name', '.').split():
        g = dict(re.findall(r'^(X|Y|WIDTH|HEIGHT)=(-?\d+)$', sh('xdotool', 'getwindowgeometry', '--shell', i), re.M)) if i.isdigit() else {}
        if len(g) == 4 and int(g['WIDTH']) > 600 and (not best or int(g['WIDTH']) > best[3]): best = (i, int(g['X']), int(g['Y']), int(g['WIDTH']), int(g['HEIGHT']))
    return best
print('install', subprocess.run(['sudo', 'apt-get', 'install', '-y', '--no-install-recommends', deb], capture_output=True).returncode, sh('dpkg-query', '-W', 'chessever'), flush=True)
sh('docker', 'pull', '-q', 'dart:stable')
subprocess.Popen(['openbox'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL); time.sleep(2)
subprocess.Popen(['/usr/bin/chessever'], stdout=open(out / 'app.log', 'wb'), stderr=subprocess.STDOUT); time.sleep(22)
w = window(); print('window', w, flush=True); sh('xdotool', 'windowmove', w[0], '10', '10'); sh('xdotool', 'windowsize', w[0], '1400', '1470'); time.sleep(3); shot('home')
w = window(); print('window', w, flush=True)
# The first card on Home is the World Rapid & Blitz; its title stands 182 pixels under the event picture's top.
sh('xdotool', 'mousemove', str(w[1] + 235), str(w[2] + 410), 'click', '1'); time.sleep(10); shot('event')
log = subprocess.Popen(['docker', 'run', '--rm', '-v', f'{here}:/p:ro', '-v', f'{out}:/o', 'dart:stable', 'sh', '-c', f'cp /p/round_log.dart /tmp/ && dart run /tmp/round_log.dart {rnd} /o/rounds.jsonl 600'])
h, m, s = map(int, at.split(':')); start = datetime.datetime.now(datetime.timezone.utc).replace(hour=h, minute=m, second=s, microsecond=0).timestamp()
time.sleep(max(12, start - time.time())); begin = time.time()
for i in range(7): time.sleep(max(0, begin + 10 * i - time.time())); shot(f'play-{i + 1}')
for i in range(6): time.sleep(max(0, begin + 110 + 40 * i - time.time())); shot(f'end-{i + 1}')
time.sleep(5); subprocess.run(['pkill', '-x', 'Chessever']); subprocess.run('docker stop -t 2 $(docker ps -q)', shell=True, capture_output=True)
print('answers noted', sum(1 for _ in open(out / 'rounds.jsonl')), flush=True)
