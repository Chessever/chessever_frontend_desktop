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
def quit_app(): subprocess.run(['taskkill', '/IM', 'Chessever.exe', '/F'], capture_output=True); time.sleep(3)
double_click(pgn('closed app.pgn', 'Closed')); time.sleep(26); shot('file-first-start'); say('file starts the app for the first time', opened('closed app.pgn'), f'{running()} running')
double_click(pgn('Größe ünd  spaces é.pgn', 'Accents')); time.sleep(10); shot('file-app-open'); say('file with accents and spaces, app open', opened('spaces'), f'{running()} running')
h = window(); u.ShowWindow(h, 6); time.sleep(3); away = bool(u.IsIconic(h)); shot('minimised')
double_click(pgn('minimised.pgn', 'Minimised')); time.sleep(10); shot('file-app-minimised'); say('window comes back', away and not u.IsIconic(h), f'was away {away}'); say('file opened while minimised', opened('minimised.pgn'))
if u.IsIconic(h): u.ShowWindow(h, 9); time.sleep(3)
a, b = pgn('first of two.pgn', 'First'), pgn('second of two.pgn', 'Second'); double_click(a); double_click(b); time.sleep(13); shot('two-files'); say('two files at once', opened('first of two.pgn') and opened('second of two.pgn'), f'{running()} running')
quit_app(); double_click(a); time.sleep(22); shot('file-app-closed'); say('app still runs', running() == 1)
quit_app()
