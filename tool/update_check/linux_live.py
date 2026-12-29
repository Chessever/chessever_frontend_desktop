"""linux_live.py <package.deb> <out>: does the installed app get its live rounds from chessever.com?
The app runs through a relay on this machine that passes every byte on unread and only notes when and how much each host answers.
Answered questions come about every 3 seconds; after refusals the app waits 6, 12, 24, 30 seconds. Runs only on a throwaway GitHub machine."""
import os, pathlib, select, socket, subprocess, sys, threading, time
deb, out = os.path.abspath(sys.argv[1]), pathlib.Path(sys.argv[2]); out.mkdir(parents=True, exist_ok=True)
seen, lock = [], threading.Lock()


def relay(client):
    try:
        head = b''
        while b'\r\n\r\n' not in head: head += client.recv(4096)
        verb, target = head.split()[:2]
        if verb != b'CONNECT': client.close(); return
        host, port = target.decode().rsplit(':', 1)
        server = socket.create_connection((host, int(port)), 15); client.sendall(b'HTTP/1.1 200 OK\r\n\r\n')
        while True:
            for side in select.select([client, server], [], [], 120)[0]:
                data = side.recv(65536)
                if not data: return
                (server if side is client else client).sendall(data)
                if side is server:
                    with lock: seen.append((time.time(), host, len(data)))
    except OSError: pass
    finally: client.close()


hub = socket.create_server(('127.0.0.1', 8899))
def serve():
    while True: threading.Thread(target=relay, args=(hub.accept()[0],), daemon=True).start()
threading.Thread(target=serve, daemon=True).start()
r = subprocess.run(['sudo', 'apt-get', 'install', '-y', '--no-install-recommends', deb], capture_output=True, text=True); print('install', r.returncode, flush=True)
print(subprocess.run(['dpkg-query', '-W', 'chessever'], capture_output=True, text=True).stdout.strip(), time.strftime('%H:%M:%SZ', time.gmtime()), flush=True)
env = {**os.environ, 'https_proxy': 'http://127.0.0.1:8899', 'http_proxy': 'http://127.0.0.1:8899'}
app = subprocess.Popen(['/usr/bin/chessever'], env=env, stdout=open(out / 'live.log', 'wb'), stderr=subprocess.STDOUT)
time.sleep(35); subprocess.run(['import', '-window', 'root', str(out / 'live-1.png')]); begin = time.time(); time.sleep(60)
subprocess.run(['import', '-window', 'root', str(out / 'live-2.png')]); subprocess.run(['pkill', '-x', 'Chessever'])
with lock: rows = list(seen)
hosts = {}
for _, host, size in rows: hosts[host] = hosts.get(host, 0) + size
print('hosts', sorted(hosts.items(), key=lambda x: -x[1])[:8], flush=True)
answers = []
for at, host, size in rows:
    if host != 'chessever.com' or at < begin or at > begin + 60: continue
    if answers and at - answers[-1][1] < .7: answers[-1][1] = at; answers[-1][2] += size
    else: answers.append([at, at, size])
print('answers of chessever.com in 60 s:', [(round(a[0] - begin, 1), a[2]) for a in answers], flush=True)
print('PASS' if len(answers) >= 12 else 'LOOK', '[linux] live rounds keep coming', len(answers), 'answers in 60 s', flush=True)
