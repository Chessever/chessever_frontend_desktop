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
def press(code):
    for down in (True, False): Q.CGEventPost(Q.kCGHIDEventTap, Q.CGEventCreateKeyboardEvent(None, code, down)); time.sleep(.02)
def playing():
    """macOS notes for which process its sound output is on, and this prints the whole note once."""
    note = sh('pmset', '-g', 'assertions'); pid = (sh('pgrep', '-f', exe).split() or ['none'])[0]
    if not n[1:]: n.append(1); print('sound notes:', [l.strip() for l in note.splitlines() if 'audio' in l.lower() or 'Created for' in l], 'app', pid, flush=True)
    return 'yes' if f'Created for PID: {pid}' in note else 'no'
def leave(pause):
    """Quits the moment a move sound plays."""
    before, t = crashes(), time.time(); heard = playing() if pause == .5 else '-'; press(124); time.sleep(pause); sh('osascript', '-e', 'tell application "ChessEver" to quit')
    while time.time() - t < 15 and sh('pgrep', '-f', exe): time.sleep(.25)
    left = bool(sh('pgrep', '-f', exe)); took = round(time.time() - t, 1); sh('pkill', '-9', '-f', exe); time.sleep(5); new = crashes() - before
    for p in new: (out / f'{arch}-{p.name}.txt').write_bytes(p.read_bytes())
    return took, left, len(new), heard
rounds, bad = 24, 0
for k in range(rounds):
    start(); time.sleep(10 if k else 24); dismiss(); at(.52, .80, 5)
    if k == 0: at(.95, .30, 1)
    for code in (123, 123, 123, 124, 124): press(code); time.sleep(.45)
    if k in (0, 5, 17): shot(f'before-quit-{k}')
    pause = (0, .05, .1, .2, .3, .5)[k % 6]; took, left, new, heard = leave(pause); bad += new > 0; print(f'quit {k + 1}, {pause} s after the move: {took} s, still running {left}, crash reports {new}, sound device open {heard}', flush=True)
print(f'RESULT {bad} of {rounds} quits crashed', flush=True)
