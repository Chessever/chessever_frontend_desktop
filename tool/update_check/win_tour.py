"""win_tour.py <installer> <out>: opens game files the way a double click does, in every state of the app. Runs only on a throwaway GitHub machine."""
import ctypes, os, pathlib, subprocess, sys, time
from ctypes import wintypes as W
from PIL import ImageGrab
new, out = os.path.abspath(sys.argv[1]), pathlib.Path(sys.argv[2]); out.mkdir(exist_ok=True)
u, s32 = ctypes.windll.user32, ctypes.windll.shell32; app, exe, n = r'C:\tour', r'C:\tour\Chessever.exe', [0]
subprocess.run([new, '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CHESSEVER_RELAUNCH=0', '/TASKS=associatechessfiles', '/DIR=' + app])
class Info(ctypes.Structure):
    _fields_ = [('cbSize', W.DWORD), ('fMask', W.ULONG), ('hwnd', W.HWND), ('lpVerb', W.LPCWSTR), ('lpFile', W.LPCWSTR), ('lpParameters', W.LPCWSTR), ('lpDirectory', W.LPCWSTR), ('nShow', ctypes.c_int), ('hInstApp', W.HINSTANCE), ('lpIDList', ctypes.c_void_p), ('lpClass', W.LPCWSTR), ('hkeyClass', W.HKEY), ('dwHotKey', W.DWORD), ('hIcon', W.HANDLE), ('hProcess', W.HANDLE)]
def double_click(path):
    i = Info(cbSize=ctypes.sizeof(Info), fMask=0x1 | 0x400, lpVerb='open', lpFile=path, lpClass='Chessever.ChessFile', nShow=1)
    if not s32.ShellExecuteExW(ctypes.byref(i)): print('could not open through the file link:', ctypes.GetLastError(), flush=True)
def shot(name): n[0] += 1; ImageGrab.grab().save(out / f'windows-{n[0]:02}-{name}.png')
def say(name, ok, detail=''): print('PASS' if ok else 'LOOK', '[windows]', name, detail, flush=True)
def running(): return subprocess.run(['tasklist', '/FI', 'IMAGENAME eq Chessever.exe', '/FO', 'CSV', '/NH'], capture_output=True, text=True, errors='replace').stdout.count('Chessever.exe')
def window():
    found = []
    @ctypes.WINFUNCTYPE(ctypes.c_bool, W.HWND, W.LPARAM)
    def each(h, _):
        r, b = W.RECT(), ctypes.create_unicode_buffer(200); u.GetWindowTextW(h, b, 200)
        if u.IsWindowVisible(h) and 'chessever' in b.value.lower(): found.append(h)
        return True
    u.EnumWindows(each, 0); return found[0] if found else None
def opened(name):
    d = pathlib.Path(os.environ['APPDATA']) / 'ChessEver'
    for p in d.rglob('chessever_app.db*'):
        try:
            if name.encode() in p.read_bytes(): return True
        except OSError: pass
    return False
def pgn(name, white):
    p = pathlib.Path(r'C:\Games') / name; p.parent.mkdir(exist_ok=True)
    p.write_text(f'[Event "Tour"]\n[White "{white}"]\n[Black "Other"]\n[Result "1-0"]\n\n1. e4 c5 2. Nf3 a6 3. g3 d6 4. Bg2 e5 1-0\n', 'utf-8'); return str(p)
def front():
    """Nothing may stand before the app while the mouse is used."""
    h = window(); u.SetWindowPos(W.HWND(h), W.HWND(-1), 0, 0, 0, 0, 0x1 | 0x2 | 0x40); time.sleep(1)
def spot(fx, fy):
    r = W.RECT(); ctypes.windll.dwmapi.DwmGetWindowAttribute(W.HWND(window()), 9, ctypes.byref(r), ctypes.sizeof(r)); return int(r.left + (r.right - r.left) * fx), int(r.top + (r.bottom - r.top) * fy)
def mouse(fx, fy, *events):
    u.SetCursorPos(*spot(fx, fy)); time.sleep(.15)
    for e in events or (0x2, 0x4): u.mouse_event(e, 0, 0, 0, 0); time.sleep(.1)
def escape():
    for up in (0, 2): u.keybd_event(0x1B, 0x01, up, 0); time.sleep(.05)
def on_home():
    """Home is marked in the side bar as long as no tab stands in front."""
    im = ImageGrab.grab().convert('RGB'); return sum(abs(a - b) for a, b in zip(im.getpixel(spot(.020, .256)), im.getpixel(spot(.020, .45)))) > 25
def drag_and_escape(fx, fy, tx, ty):
    """Picks a card up, presses Escape on the way and lets go."""
    say('the event is open', not on_home()); mouse(fx, fy, 0x2); time.sleep(.4)
    for i in range(1, 16): u.SetCursorPos(*spot(fx + (tx - fx) * i / 20, fy + (ty - fy) * i / 20)); time.sleep(.04)
    time.sleep(.6); shot('dragging'); escape(); time.sleep(1); shot('escape-while-dragging'); say('Escape while dragging leaves the tab open', not on_home())
    u.mouse_event(0x4, 0, 0, 0, 0); time.sleep(2); shot('let-go'); say('nothing opened or closed after letting go', not on_home())
    escape(); time.sleep(2); shot('next-escape'); say('the next Escape closes the tab', on_home())
def quit_app(): subprocess.run(['taskkill', '/IM', 'Chessever.exe', '/F'], capture_output=True); time.sleep(3)
double_click(pgn('closed app.pgn', 'Closed')); time.sleep(26); shot('file-first-start'); say('file starts the app for the first time', opened('closed app.pgn'), f'{running()} running')
double_click(pgn('Größe ünd  spaces é.pgn', 'Accents')); time.sleep(10); shot('file-app-open'); say('file with accents and spaces, app open', opened('spaces'), f'{running()} running')
h = window(); u.ShowWindow(h, 6); time.sleep(3); away = bool(u.IsIconic(h)); shot('minimised')
double_click(pgn('minimised.pgn', 'Minimised')); time.sleep(10); shot('file-app-minimised'); say('window comes back', away and not u.IsIconic(h), f'was away {away}'); say('file opened while minimised', opened('minimised.pgn'))
if u.IsIconic(h): u.ShowWindow(h, 9); time.sleep(3)
a, b = pgn('first of two.pgn', 'First'), pgn('second of two.pgn', 'Second'); double_click(a); double_click(b); time.sleep(13); shot('two-files'); say('two files at once', opened('first of two.pgn') and opened('second of two.pgn'), f'{running()} running')
quit_app(); double_click(a); time.sleep(22); shot('file-app-closed'); say('app still runs', running() == 1)
quit_app(); subprocess.Popen([exe], cwd=app); time.sleep(24); front(); mouse(.22, .85); time.sleep(12); shot('event'); drag_and_escape(.25, .80, .60, .55)
quit_app()
