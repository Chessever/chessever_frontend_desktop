"""Linux has no in-app updater: people install the new .deb over the old one."""
import glob, os, shutil, pathlib, sqlite3, subprocess, sys, time, json, re, hashlib
OLD, NEW, OUT = map(os.path.abspath, sys.argv[1:4])
out = pathlib.Path(OUT); out.mkdir(parents=True, exist_ok=True)
data = pathlib.Path.home() / '.local/share'
res = {}
def check(n, ok, d=''):
    res[n] = bool(ok); print('PASS' if ok else 'FAIL', n, d, flush=True)
def install(p):
    r = subprocess.run(['sudo', 'apt-get', 'install', '-y', '--no-install-recommends', p], capture_output=True, text=True)
    check('install ' + pathlib.Path(p).name[:40], r.returncode == 0, r.stderr[-300:])
    print(subprocess.run(['dpkg-query', '-W', 'chessever'], capture_output=True, text=True).stdout)
def settings():
    return next(iter(data.rglob('shared_preferences.json')), None)
def theme():
    p = settings()
    return next((v for k, v in json.loads(p.read_text()).items() if k.endswith('appearance.mode.v1')), None) if p else None
def account():
    for p in data.rglob('shared_preferences.json'):
        for k, v in json.loads(p.read_text()).items():
            m = 'auth-token' in k and re.search(r'"user":\{"id":"([0-9a-f-]{36})"', str(v).replace(' ', ''))
            if m: return hashlib.sha256(m.group(1).encode()).hexdigest()[:12]
def count():
    return len(subprocess.run(['pgrep', '-x', 'Chessever'], capture_output=True, text=True).stdout.split())
def run(name, secs=15, links=False):
    p = subprocess.Popen(['/usr/bin/chessever'], stdout=open(out / f'{name}.log', 'wb'), stderr=subprocess.STDOUT)
    time.sleep(secs)
    subprocess.run(['import', '-window', 'root', str(out / f'{name}.png')])
    if links:
        n = count()
        o = subprocess.run(['gtk-launch', 'com.chessever', 'chessever://billing/cancel'], capture_output=True, text=True); time.sleep(8)
        print('link', o.returncode, o.stderr[-200:], n, count())
        check('payment link reuses the open app', o.returncode == 0 and n == count() == 1)
        subprocess.run(['import', '-window', 'root', str(out / f'{name}-link.png')])
    alive = p.poll() is None
    check(name + ' runs', alive, p.poll())
    t = (out / f'{name}.log').read_text(errors='replace')
    print('\n'.join(l[:200] for l in t.splitlines()[:60]))
    subprocess.run(['pkill', '-f', '/opt/chessever/Chessever']); time.sleep(3)
    return t
install(OLD); run('1-old'); look = theme(); who = account(); check('old app has an account', who)
dbs = [p for r in (data, pathlib.Path.home() / 'Documents') if r.exists() for p in r.rglob('chessever_app.db')]
print(dbs)
for d in dbs:
    c = sqlite3.connect(d); c.execute("INSERT OR REPLACE INTO key_value_store VALUES('update-check','kept','string')"); c.commit(); c.close()
install(NEW); t = run('2-new'); check('first frame drawn', 'first frame' in t)
check('light or dark choice is unchanged', look and theme() == look, (look, theme()))
check('has a database', dbs)
for d in dbs:
    c = sqlite3.connect(d)
    check('saved settings row survived', c.execute("SELECT value FROM key_value_store WHERE key='update-check'").fetchone() == ('kept',))
    check('database is healthy', c.execute('PRAGMA integrity_check').fetchone() == ('ok',)); c.close()
check('same account after the update', who and account() == who)
run('3-new-again', links=True)
subprocess.run(['gtk-launch', 'com.chessever', 'chessever://billing/cancel']); time.sleep(15)
check('payment link opens one app when closed', count() == 1, count())
subprocess.run(['pkill', '-x', 'Chessever']); time.sleep(2)
p = settings(); folder = p.parent
shutil.rmtree(folder); run('4-new-install', 12)
check('a new install follows the computer', theme() == 'system', theme())
shutil.rmtree(folder); folder.mkdir()
(folder / 'shared_preferences.json').write_text('{"flutter.desktop_offline_access_verified_at_ms":1}')
run('5-signed-out-update', 12); check('someone signed out stays dark', theme() == 'dark', theme())
print('\n'.join(f'{"PASS" if v else "FAIL"}  {k}' for k, v in res.items()))
sys.exit(0 if all(res.values()) else 1)
